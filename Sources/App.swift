import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct ViziOGApp: App {
    @AppStorage("showRemote") private var showRemote = true
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = Controller(demo: CommandLine.arguments.contains("--preview"))

    var body: some Scene {
        Window("vizi.OG", id: "main") {
            MainView().environmentObject(model).preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1136, height: 806)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .toolbar) {
                Toggle("Show menu bar remote", isOn: $showRemote)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Connection…") { model.connectionOpen = true }
                    .keyboardShortcut(",", modifiers: .command).disabled(model.writing || model.connectionOpen)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Undo sound adjustment") { model.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!model.ready || model.history.isEmpty || model.writing || model.connectionOpen)
            }
            CommandMenu("Soundbar") {
                Button("Refresh") { Task { await model.refresh(force: true) } }
                    .keyboardShortcut("r", modifiers: .command).disabled(model.isDemo || model.writing || model.connectionOpen)
                Divider()
                Group {
                    Button(model.enabled(.mute) ? "Unmute" : "Mute") { model.toggle(.mute) }
                        .keyboardShortcut("m", modifiers: [.command, .shift])
                    Button("Volume up") { model.step(.volume, 1) }.keyboardShortcut(.upArrow, modifiers: .command)
                    Button("Volume down") { model.step(.volume, -1) }.keyboardShortcut(.downArrow, modifiers: .command)
                    Divider()
                    ForEach(Preset.builtIns) { preset in Button(preset.name) { model.apply(preset) } }
                }.disabled(!model.ready || model.connectionOpen)
            }
        }
        MenuBarExtra("vizi.OG", systemImage: "hifispeaker.2", isInserted: $showRemote) {
            MiniRemote().environmentObject(model)
        }.menuBarExtraStyle(.window)
    }
}

struct MainView: View {
    @EnvironmentObject private var model: Controller
    @Environment(\.scenePhase) private var phase
    var body: some View {
        GeometryReader { proxy in
            let pad: CGFloat = proxy.size.width < 1020 ? 18 : 26
            let compact = proxy.size.height < 735
            VStack(spacing: 0) {
                TopBar().frame(height: compact ? 56 : 70)
                HStack(spacing: 20) {
                    Room().frame(maxWidth: .infinity)
                    SoundControls().frame(width: min(480, max(350, proxy.size.width*0.352)))
                }
                .frame(maxHeight: .infinity)
                PresetsBar().padding(.top, compact ? 14 : 23).padding(.bottom, compact ? 18 : 26)
            }
            .padding(.horizontal, pad)
            .frame(maxWidth: 1460, maxHeight: 1010)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(minWidth: 968, minHeight: 702)
        .foregroundStyle(.white)
        .background(Color.canvas)
        .ignoresSafeArea(.container, edges: .top)
        .tint(Color.ember)
        .sheet(isPresented: $model.connectionOpen, onDismiss: {
            if !model.isDemo { Task { await model.refresh(force: true) } }
        }) { ConnectionSheet().environmentObject(model) }
        .alert("Start Bluetooth pairing?", isPresented: $model.confirmBluetooth) {
            Button("Start pairing") { model.bluetoothPair() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This may interrupt the current audio. Select the bar in your player’s Bluetooth settings.") }
        .alert("Raise volume to \(model.confirmVolume ?? 0)?", isPresented: .presenting($model.confirmVolume), presenting: model.confirmVolume) { volume in
            Button("Raise volume") { model.approveVolume(volume) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("The current level is \(model.number(.volume)) out of \(Setting.volume.range.upperBound). This could be loud. You can lower it with ⌘↓.") }
        .alert("Use the saved volume?", isPresented: .presenting($model.confirmPreset), presenting: model.confirmPreset) { preset in
            Button("Keep current volume") { model.apply(preset, includingVolume: false) }
            Button("Use volume " + (preset.volumeLabel ?? "")) { model.apply(preset, includingVolume: true) }
            Button("Cancel", role: .cancel) {}
        } message: { preset in
            Text("“\(preset.name)” includes volume \(preset.volumeLabel ?? ""). The current level is \(model.number(.volume)).")
        }
        .task { await model.start() }
        .onChange(of: phase) { if phase == .active { Task { await model.refresh() } } }
    }
}

struct TopBar: View {
    @EnvironmentObject private var model: Controller
    private var status: String {
        if model.isDemo { return "Offline preview" }
        if model.writing { return "Applying…" }
        if model.isOnline { return "Connected" }
        if model.checking { return "Connecting…" }
        return model.needsSetup ? "Set up" : "Offline"
    }
    var body: some View {
        HStack(spacing: 10) {
            Brand()
            ViziOGWordmark(size: 23)
            Spacer(minLength: 12)
            if let message = model.notice {
                Text(message).foregroundStyle(Color.dim).font(.system(size: 12))
                    .lineLimit(2).multilineTextAlignment(.trailing).padding(.trailing, 6)
            }
            if !model.history.isEmpty {
                SymbolButton(icon: "arrow.uturn.backward", name: "Undo sound adjustment (⌘Z)") { model.undo() }
                    .disabled(model.writing || !model.ready)
            }
            Button { model.connectionOpen = true } label: {
                HStack(spacing: 9) {
                    let color: Color = model.isOnline && !model.writing ? .mintLight : .ember
                    Circle().fill(color).frame(width: 7, height: 7).shadow(color: color.opacity(0.3), radius: 4)
                    Text(status).foregroundStyle(color)
                    Rectangle().fill(Color.rule).frame(width: 1, height: 15).padding(.horizontal, 3)
                    Text("SB3851-D0").foregroundStyle(Color(white: 0.84)).fontWeight(.medium)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.dim)
                }
                .font(.system(size: 13)).fixedSize().padding(.horizontal, 9).frame(height: 34)
            }.buttonStyle(PressStyle()).disabled(model.writing).help("Connection and Wi-Fi setup")
            Rectangle().fill(Color.rule).frame(width: 1, height: 19)
            SymbolButton(icon: "arrow.triangle.2.circlepath", name: "Refresh from soundbar (⌘R)", fontSize: 16) {
                Task { await model.refresh(force: true) }
            }.disabled(model.writing || model.isDemo || model.needsSetup)
            SymbolButton(icon: "gearshape", name: "Connection and Wi-Fi setup (⌘,)", fontSize: 17) {
                model.connectionOpen = true
            }.disabled(model.writing)
        }.padding(.leading, 70)
            .background(WindowDragSurface())
    }
}

struct WindowDragSurface: NSViewRepresentable {
    final class Bar: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { window?.zoom(nil) } else { window?.performDrag(with: event) }
        }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.backgroundColor = NSColor(Color.canvas)
        }
    }
    func makeNSView(context: Context) -> NSView { Bar() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct ViziOGWordmark: View {
    let size: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Text("vizi").foregroundStyle(.white)
            Text(".OG").foregroundStyle(Color.ember)
        }
        .font(.system(size: size, weight: .bold))
        .tracking(-0.03 * size)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("vizi.OG")
    }
}
