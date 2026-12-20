import SwiftUI

extension Preset {
    var accent: Color {
        switch id {
        case "balanced": .ember
        case "cinema": Color(red: 0.68, green: 0.60, blue: 1)
        case "dialogue": Color(red: 0.42, green: 0.83, blue: 0.88)
        case "music": .mintLight
        case "night": Color(red: 0.53, green: 0.69, blue: 1)
        default: .ember
        }
    }
    var volumeLabel: String? {
        if case .number(let n) = mix[.volume] { return String(n) }
        return nil
    }
    var summary: String {
        let order = [Setting.eq] + Setting.levels + Setting.modes + [.volume]
        return order.compactMap { key in
            guard let value = mix[key] else { return nil }
            switch value {
            case .number(let n): return key.label + " " + key.display(n)
            case .text(let s): return key.label + " " + s
            }
        }.joined(separator: "  ·  ")
    }
}

struct PresetTile: View {
    let item: Preset
    let selected: Bool
    @EnvironmentObject var model: Controller
    @State private var hover = false
    var body: some View {
        Button { model.apply(item) } label: {
            HStack(spacing: 12) {
                Image(systemName: item.symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(item.accent)
                    .frame(width: 38, height: 38)
                    .background(item.accent.opacity(selected ? 0.18 : 0.105), in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name).font(.system(size: 15, weight: .semibold))
                    Text(item.subtitle).font(.system(size: 12)).foregroundStyle(Color.dim)
                }.lineLimit(1)
                Spacer(minLength: 0)
            }.padding(.horizontal, 15)
                .frame(maxWidth: .infinity).frame(height: 78)
                .background(selected ? item.accent.opacity(0.115) : Color.white.opacity(hover ? 0.087 : 0.048),
                            in: RoundedRectangle(cornerRadius: 15))
                .overlay {
                    RoundedRectangle(cornerRadius: 15).strokeBorder(selected ? item.accent.opacity(0.87) : Color.rule, lineWidth: selected ? 1.3 : 1)
                }
                .overlay(alignment: .topTrailing) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(item.accent).padding(9)
                    }
                }
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }.help(item.summary)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityHint(item.summary)
            .disabled(!model.ready)
            .animation(.easeOut(duration: 0.15), value: selected)
    }
}

struct PresetsBar: View {
    @EnvironmentObject var model: Controller
    @State private var showSave = false
    @State private var update: Preset?
    @State private var inspect: Preset?
    var body: some View {
        VStack(spacing: 13) {
            HStack(spacing: 13) {
                Text("Presets").font(.system(size: 20, weight: .semibold))
                if let current = model.activePreset, current.isPersonal {
                    Label(current.name, systemImage: "bookmark.fill")
                        .foregroundStyle(Color.ember).lineLimit(1)
                }
                Spacer()
                Button {
                    inspect = model.activePreset ?? model.saved.first ?? Preset.builtIns[0]
                } label: {
                    Label("Library", systemImage: "books.vertical").padding(.horizontal, 8).frame(height: 30)
                }.buttonStyle(PressStyle()).foregroundStyle(Color.dim).help("Compare presets, manage your mixes or import browser profiles")
                if !model.saved.isEmpty {
                    Menu {
                        ForEach(model.saved) { item in
                            Button { model.apply(item) } label: {
                                let suffix = item.volumeLabel.map { "  ·  Vol " + $0 } ?? ""
                                if item.id == model.activePreset?.id { Label(item.name + suffix, systemImage: "checkmark") }
                                else { Text(item.name + suffix) }
                            }.disabled(!model.ready)
                        }
                        Divider()
                        Button("Manage presets…") { inspect = model.saved.first }
                    } label: {
                        Label("My presets (\(model.saved.count))", systemImage: "bookmark")
                    }.menuStyle(.borderlessButton).fixedSize()
                    Button { update = model.suggestedPreset } label: {
                        Label("Update preset", systemImage: "arrow.triangle.2.circlepath")
                            .font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 9).frame(height: 30)
                            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
                    }.buttonStyle(PressStyle()).disabled(!model.ready || model.writing)
                        .help("Save the current sound over a personal preset")
                }
                Button { showSave = true } label: {
                    Label("Save current", systemImage: "plus").font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.ember).padding(.horizontal, 11).frame(height: 30)
                        .background(Color.ember.opacity(0.095), in: RoundedRectangle(cornerRadius: 9))
                }.buttonStyle(PressStyle(tint: .ember)).disabled(!model.ready || model.writing)
                    .keyboardShortcut("s", modifiers: .command)
            }
            HStack(spacing: 12) {
                ForEach(Preset.builtIns) { preset in
                    PresetTile(item: preset, selected: model.activePreset?.id == preset.id)
                        .contextMenu {
                            Button("Compare with current sound…") { inspect = preset }
                            Button("Apply " + preset.name) { model.apply(preset) }.disabled(!model.ready)
                        }
                }
            }
        }.sheet(isPresented: $showSave) { SaveSheet().environmentObject(model) }
            .sheet(item: $update) { UpdateSheet(initial: $0).environmentObject(model) }
            .sheet(item: $inspect) { preset in
                Comparison(initial: preset).environmentObject(model)
            }
    }
}

extension Binding where Value == Bool {
    static func presenting<T>(_ item: Binding<T?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }
}

struct SaveSheet: View {
    @EnvironmentObject private var model: Controller
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var volume = false
    @State private var error: String?
    @FocusState private var focus: Bool
    @State private var matching: Preset?
    private var duplicate: Preset? {
        let proposed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.saved.first { $0.name.localizedCaseInsensitiveCompare(proposed) == .orderedSame }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            Text("Save preset").font(.system(size: 21, weight: .semibold))
            TextField("Preset name", text: $name).controlSize(.large).focused($focus)
            if let duplicate {
                Button("Update “\(duplicate.name)” instead…") { matching = duplicate }
                    .buttonStyle(.plain).foregroundStyle(Color.ember)
            }
            Toggle("Include volume (\(model.number(.volume)))", isOn: $volume)
            Text("Saves your levels, balance, AV delay, EQ and modes on this Mac. Mute and input stay independent.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let error { Text(error).foregroundStyle(Color.ember).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    do { try model.save(name, volume: volume); dismiss() }
                    catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction).disabled(duplicate != nil || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .buttonStyle(.borderedProminent)
            }.controlSize(.large)
        }.padding(26).frame(width: 390).background(Color.panel).tint(Color.ember)
            .preferredColorScheme(.dark).onAppear { focus = true }
            .sheet(item: $matching) { target in
                UpdateSheet(initial: target, fixedTarget: true) { dismiss() }.environmentObject(model)
            }
            .onChange(of: name) { error = nil }
    }
}

/// Review only the differences. Saving here never sends settings to the soundbar.
struct UpdateSheet: View {
    @EnvironmentObject private var model: Controller
    @Environment(\.dismiss) private var dismiss
    @State private var targetID: String
    @State private var includeVolume: Bool
    @State private var error: String?
    let fixedTarget: Bool
    let saved: () -> Void

    init(initial: Preset, fixedTarget: Bool = false, saved: @escaping () -> Void = {}) {
        _targetID = State(initialValue: initial.id)
        _includeVolume = State(initialValue: initial.mix[.volume] != nil)
        self.fixedTarget = fixedTarget
        self.saved = saved
    }
    private var target: Preset? { model.saved.first { $0.id == targetID } }
    private var proposed: Mix {
        model.mix.filter { Setting.presetKeys.contains($0.key) || (includeVolume && $0.key == .volume) }
    }
    private var differences: [Setting] {
        let before = target?.mix ?? [:], after = proposed
        return ([Setting.eq] + Setting.levels + Setting.modes + [.volume]).filter { before[$0] != after[$0] }
    }
    private func display(_ key: Setting, _ value: AudioValue?) -> String {
        switch value {
        case .number(let n): return key.display(n)
        case .text(let s): return s
        case nil: return "Excluded"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Update preset").font(.system(size: 21, weight: .semibold))
            if fixedTarget {
                Label(target?.name ?? "Preset unavailable", systemImage: "bookmark.fill").foregroundStyle(Color.ember)
            } else {
                Picker("Preset", selection: $targetID) {
                    ForEach(model.saved) { Text($0.name).tag($0.id) }
                }.controlSize(.large)
                    .onChange(of: targetID) { includeVolume = target?.mix[.volume] != nil; error = nil }
            }
            Toggle("Include current volume (\(model.number(.volume)))", isOn: $includeVolume)
            if !model.ready {
                Text("Reconnect to the soundbar before updating.").foregroundStyle(Color.ember)
            } else if differences.isEmpty {
                Text("This preset already matches your current settings.").foregroundStyle(Color.dim)
            } else {
                VStack(spacing: 8) {
                    HStack {
                        Text("Changes")
                        Spacer()
                        Text("Saved").frame(width: 82, alignment: .trailing)
                        Text("Current").frame(width: 108, alignment: .trailing)
                    }.foregroundStyle(Color.dim).font(.system(size: 12))
                    Divider()
                    ForEach(differences) { key in
                        HStack {
                            Text(key.label)
                            Spacer()
                            Text(display(key, target?.mix[key])).foregroundStyle(Color.dim)
                            Image(systemName: "arrow.right").font(.system(size: 10)).foregroundStyle(Color.dim)
                                .frame(width: 22)
                            Text(display(key, proposed[key])).foregroundStyle(Color.ember)
                                .frame(width: 78, alignment: .trailing)
                        }.monospacedDigit()
                    }
                }.padding(14).background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
                Text("This replaces the saved settings on this Mac. The soundbar won’t change.")
                    .foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
            }
            if let error { Text(error).foregroundStyle(Color.ember).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Update preset") {
                    guard let target else { return }
                    do {
                        try model.update(target, volume: includeVolume)
                        dismiss()
                        saved()
                    } catch { self.error = error.localizedDescription }
                }.disabled(!model.ready || model.writing || target == nil || differences.isEmpty)
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }.controlSize(.large)
        }.padding(24).frame(width: 420).background(Color.panel).tint(Color.ember)
            .preferredColorScheme(.dark)
    }
}
