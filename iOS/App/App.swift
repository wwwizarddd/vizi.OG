import SwiftUI

@main
@MainActor
struct ViziOGApp: App {
    @StateObject private var model: Controller
    @Environment(\.scenePhase) private var phase

    init() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--ui-test") || args.contains("--preview") ||
            ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            let id = UUID().uuidString
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(id)
            let library = Library(folder: folder, account: id)
            if args.contains("--ui-test") && args.contains("--pending") {
                let fixture = Device(ip: "192.168.0.1", auth: "fixture", identifier: "demo")
                try? library.saveSetup(PendingSetup(device: fixture, waitingForHome: true, reportedAddress: nil))
            }
            let isolated = Controller(library: library, demo: args.contains("--preview"))
            if isolated.pendingSetup != nil { try? library.deleteSetup() }
            if args.contains("--cinema") { isolated.apply(Preset.builtIns[1]) }
            if args.contains("--connection") { isolated.connectionOpen = true }
            _model = StateObject(wrappedValue: isolated)
            return
        }
        #endif
        _model = StateObject(wrappedValue: Controller())
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                Color.canvas.ignoresSafeArea()
                if model.needsSetup {
                    Welcome()
                } else if model.ready {
                    Remote()
                } else {
                    Reconnect()
                }
            }
            .sheet(isPresented: $model.connectionOpen, onDismiss: {
                if !model.isDemo && !model.isOnline { Task { await model.refresh(force: true) } }
            }) { ConnectionSheet().presentationBackground(Color.canvas) }
            .overlay(alignment: .bottom) {
                if let text = model.notice {
                    Text(text).font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
                        .padding(.vertical, 12).padding(.horizontal, 18)
                        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 20))
                        .padding().allowsHitTesting(false)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.2), value: model.notice)
            .environmentObject(model).preferredColorScheme(.dark).tint(.ember)
            .task { await model.start() }
            .onChange(of: phase) { _, current in
                if current == .active {
                    Task { await model.refresh() }
                } else {
                    model.preview.cancel()
                }
            }
        }
    }
}

struct Brand: View {
    var body: some View {
        HStack(spacing: 2.6) {
            ForEach(Array([10,20,28,17,9].enumerated()), id: \.offset) { _, height in
                Capsule().fill(Color.ember).frame(width: 3.8, height: CGFloat(height))
            }
            HStack(spacing: 0) {
                Text("vizi").foregroundStyle(.white)
                Text(".OG").foregroundStyle(Color.ember)
            }.font(.system(size: 26, weight: .bold, design: .rounded)).tracking(-0.8).padding(.leading, 6)
        }.accessibilityElement(children: .ignore).accessibilityLabel("vizi.OG")
    }
}

private struct Welcome: View {
    @EnvironmentObject var model: Controller
    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    Brand().scaleEffect(1.14).padding(.top, 28)
                    Spacer(minLength: 26)
                    Image("Room").resizable().scaledToFit()
                        .mask(LinearGradient(colors: [.clear,.black,.black,.clear], startPoint: .top, endPoint: .bottom)
                            .overlay(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.08),
                                .init(color: .black, location: 0.76),.init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)))
                        .accessibilityHidden(true)
                    VStack(spacing: 15) {
                        Text("Your room.\nYour sound.").font(.system(.largeTitle, design: .rounded, weight: .bold)).tracking(-0.8)
                        Text("Control your VIZIO SB3851-D0 directly over Wi-Fi. No account or Mac required.")
                            .font(.body).foregroundStyle(Color.dim).lineSpacing(3)
                            .frame(maxWidth: 330)
                        if let issue = model.issue { Text(issue).font(.callout).foregroundStyle(Color.ember) }
                    }.multilineTextAlignment(.center).padding(.horizontal, 24)
                    Spacer(minLength: 32)
                    VStack(spacing: 10) {
                        Button { model.connectionOpen = true } label: {
                            Label("Connect a soundbar", systemImage: "wifi").font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 56)
                                .background(Color.ember, in: RoundedRectangle(cornerRadius: 17)).foregroundStyle(.black)
                        }.accessibilityIdentifier("start.connect")
                        Button { model.enterDemo() } label: {
                            Text("Preview offline").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                        }.foregroundStyle(.white).accessibilityIdentifier("start.preview")
                    }.buttonStyle(.plain).padding(.horizontal, 24).padding(.bottom, 20)
                }.frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }.scrollBounceBehavior(.basedOnSize)
        }
    }
}

private struct Reconnect: View {
    @EnvironmentObject var model: Controller
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Brand().padding(.top, 20)
                Image("Room").resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 22))
                    .opacity(0.56).accessibilityHidden(true)
                if model.checking { ProgressView().tint(.ember) }
                Text(model.checking ? "Finding your soundbar…" : "Soundbar unavailable")
                    .font(.title2.bold())
                Text(model.issue ?? "Keep your iPhone and soundbar on the same Wi-Fi network.")
                    .foregroundStyle(Color.dim)
                if !model.checking {
                    Button("Try again") { Task { await model.refresh(force: true) } }
                        .buttonStyle(.borderedProminent).foregroundStyle(.black).controlSize(.large)
                }
                Button("Connection settings") { model.connectionOpen = true }
                    .frame(minHeight: 44)
                Button("Preview offline") { model.enterDemo() }.foregroundStyle(.white)
            }.multilineTextAlignment(.center).padding(20)
        }
    }
}
