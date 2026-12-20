import SwiftUI

struct MiniRemote: View {
    @EnvironmentObject private var model: Controller
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        VStack(spacing: 14) {
            HStack {
                ViziOGWordmark(size: 17)
                Spacer()
                if model.writing || model.checking { ProgressView().controlSize(.mini) }
                Text(model.isDemo ? "Preview" : model.ready ? model.text(.input) : "Offline")
                    .foregroundStyle(Color.dim)
            }
            if model.ready && !model.connectionOpen {
                HStack(spacing: 9) {
                    SymbolButton(icon: model.enabled(.mute) ? "speaker.slash.fill" : "speaker.wave.2.fill", name: "Toggle mute", size: 34, fontSize: 17) { model.toggle(.mute) }
                        .foregroundStyle(model.enabled(.mute) ? Color.ember : Color.white)
                    Spacer()
                    SymbolButton(icon: "minus", name: "Volume down") { model.step(.volume,-1) }
                    Text("\(model.number(.volume))").font(.system(size: 23, weight: .medium, design: .rounded)).monospacedDigit().frame(width: 46)
                    SymbolButton(icon: "plus", name: "Volume up") {
                        model.step(.volume,1)
                        if model.confirmVolume != nil { showApp() }
                    }
                }.padding(.horizontal, 8).padding(.vertical, 6).background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 11))
                Menu {
                    ForEach(Preset.builtIns + model.saved) { item in
                        Button(item.name) {
                            model.apply(item)
                            if model.confirmPreset != nil { showApp() }
                        }
                    }
                } label: { Text(model.activePreset?.name ?? "Choose a preset") }
                    .controlSize(.large).disabled(model.writing)
                if let notice = model.notice { Text(notice).font(.caption).foregroundStyle(Color.ember).fixedSize(horizontal: false, vertical: true) }
            } else {
                Text(model.connectionOpen ? "Finish setup in the main window." : "Turn on the bar or check your connection.")
                    .foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                Button("Show window") { showApp() }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }.buttonStyle(.plain).foregroundStyle(Color.dim)
        }.padding(16).frame(width: 266)
            .background(Color.panel).preferredColorScheme(.dark).tint(Color.ember)
            .task { await model.refresh() }
    }
    private func showApp() {
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "main")
        if let main = NSApp.windows.first(where: { $0.title == "vizi.OG" }) {
            main.deminiaturize(nil)
            main.makeKeyAndOrderFront(nil)
        }
    }
}
