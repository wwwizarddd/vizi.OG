import SwiftUI

struct Comparison: View {
    @EnvironmentObject private var model: Controller
    @Environment(\.dismiss) private var dismiss
    @State private var selection: String?
    @State private var confirmDelete = false
    @State private var editing = false
    @State private var update: Preset?
    @State private var restoreVolume = false
    @State private var newName = ""
    @State private var message: String?

    init(initial: Preset) {
        _selection = State(initialValue: initial.id)
    }
    private var item: Preset {
        (model.saved + Preset.builtIns).first { $0.id == selection } ?? Preset.builtIns[0]
    }
    private func format(_ value: AudioValue?, _ key: Setting) -> String {
        switch value {
        case .number(let n): key.display(n)
        case .text(let t): t
        case nil: "—"
        }
    }

    private func row(_ key: Setting) -> some View {
        let saved = item.mix[key]
        let applies = saved != nil && (key != .volume || restoreVolume)
        let differs = applies && saved != model.mix[key]
        return HStack {
            Text(key.label)
            Spacer()
            Text(format(model.mix[key],key)).foregroundStyle(Color.dim).frame(width: 64, alignment: .trailing)
            Image(systemName: "arrow.right").font(.system(size: 10)).foregroundStyle(Color.dim)
                .frame(width: 24).opacity(differs ? 1 : 0)
            Text(applies ? format(saved,key) : "Keep")
                .fontWeight(differs ? .semibold : .regular)
                .foregroundStyle(differs ? Color.ember : (applies ? .white : Color.dim))
                .frame(width: 63, alignment: .trailing)
        }.monospacedDigit().frame(height: 23)
    }
    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Preset library").font(.system(size: 21, weight: .semibold))
                Spacer()
                SymbolButton(icon: "xmark.circle.fill", name: "Close", fontSize: 20) { dismiss() }
                    .foregroundStyle(Color.dim).keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 18) {
                VStack(spacing: 8) {
                    List(selection: $selection) {
                        if !model.saved.isEmpty {
                            Section("My presets") {
                                ForEach(model.saved) { item in
                                    Label(item.name, systemImage: item.symbol).tag(item.id).lineLimit(1)
                                }
                            }
                        }
                        Section("Built in") {
                            ForEach(Preset.builtIns) { item in
                                Label(item.name, systemImage: item.symbol).tag(item.id)
                            }
                        }
                    }.scrollContentBackground(.hidden)
                        .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 12))
                        .onChange(of: selection) { restoreVolume = false }
                    Button {
                        do {
                            let count = try model.importLegacy()
                            message = count == 0 ? "No new profiles found in ~/.vizio-control/profiles. Existing names were kept." : "Imported \(count) new preset\(count == 1 ? "" : "s")."
                        } catch { message = error.localizedDescription }
                    } label: {
                        Label("Import browser profiles", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity, minHeight: 30)
                    }.buttonStyle(PressStyle()).foregroundStyle(Color.dim)
                        .help("Import new profile names from the original controller on this Mac.")
                }.frame(width: 205)
                VStack(spacing: 3) {
                    HStack {
                        Text(item.name).font(.system(size: 18, weight: .semibold)).lineLimit(1).help(item.name)
                        Spacer()
                        if item.isPersonal {
                            Button("Update…") { update = item }
                                .disabled(!model.ready || model.writing).help("Replace this preset with your current sound")
                            SymbolButton(icon: "pencil", name: "Rename") { newName = item.name; editing = true }
                            SymbolButton(icon: "trash", name: "Delete") { confirmDelete = true }
                        }
                    }.frame(height: 34)
                    HStack {
                        Text("Setting")
                        Spacer()
                        Text("Current")
                        Text("Preset").frame(width: 96, alignment: .trailing)
                    }
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.dim)
                    .padding(.top, 7).padding(.bottom, 5)
                    Divider()
                    ForEach([Setting.eq] + Setting.levels + Setting.modes + [.volume]) { key in row(key) }
                    Spacer()
                    HStack {
                        if let volume = item.volumeLabel {
                            Toggle("Set volume to " + volume, isOn: $restoreVolume).toggleStyle(.checkbox)
                        }
                        Spacer()
                        Button("Apply preset") {
                            model.apply(item, includingVolume: restoreVolume)
                            dismiss()
                        }.buttonStyle(.borderedProminent).controlSize(.large).disabled(!model.ready || model.writing)
                    }
                }.frame(width: 326)
            }.frame(height: 440)
        }.padding(23).background(Color.panel)
            .foregroundStyle(.white).tint(Color.ember).preferredColorScheme(.dark)
            .sheet(item: $update) { UpdateSheet(initial: $0, fixedTarget: true).environmentObject(model) }
            .alert("Delete “\(item.name)”?", isPresented: $confirmDelete) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    do { try model.delete(item); selection = model.saved.first?.id ?? "balanced" }
                    catch { message = error.localizedDescription }
                }
            } message: { Text("This removes the copy in vizi.OG. The current sound won’t change.") }
            .alert("Rename preset", isPresented: $editing) {
                TextField("Name", text: $newName)
                Button("Cancel", role: .cancel) {}
                Button("Rename") {
                    do { try model.rename(item, to: newName) } catch { message = error.localizedDescription }
                }
            }
            .alert("Preset library", isPresented: .presenting($message), presenting: message) { _ in Button("OK") {} }
                message: { Text($0) }
    }
}
