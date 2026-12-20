import SwiftUI

struct PresetLibrary: View {
    @EnvironmentObject private var model: Controller
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { saving = true } label: {
                        Label("Save current mix", systemImage: "plus.circle.fill")
                            .font(.headline).frame(minHeight: 34)
                    }
                    .accessibilityIdentifier("library.save")
                    .disabled(!model.ready || model.writing)
                    ForEach(model.saved) { row($0) }
                } header: {
                    Text("My presets")
                } footer: {
                    if model.saved.isEmpty {
                        Text("Tune the room, then save a mix to keep it on this iPhone.")
                    }
                    if !model.ready {
                        Text("Reconnect to your soundbar to save, compare or apply presets.")
                    }
                }
                .listRowBackground(Color.panel)

                Section {
                    ForEach(Preset.builtIns) { row($0) }
                } header: {
                    Text("Built in")
                } footer: {
                    Text("Tap a preset to compare it with your current sound. Built-in presets leave volume, rear balance and AV delay alone.")
                }
                .listRowBackground(Color.panel)
            }
            .scrollContentBackground(.hidden).background(Color.canvas)
            .navigationTitle("Preset library")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $saving) { SaveMix() }
        }
        .tint(Color.ember).preferredColorScheme(.dark)
    }

    private func row(_ item: Preset) -> some View {
        NavigationLink {
            MixDetail(id: item.id) { dismiss() }
        } label: {
            MixIdentity(item: item, selected: model.ready && model.activePreset?.id == item.id)
        }
        .accessibilityIdentifier("library." + item.id)
    }
}

private struct MixIdentity: View {
    let item: Preset
    let selected: Bool
    var expanded = false

    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: item.symbol)
                .font(.title3.weight(.semibold))
                .frame(width: 42, height: 42)
                .foregroundStyle(item.accent)
                .background(item.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 13))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(expanded ? .title2.bold() : .headline)
                    .foregroundStyle(.white)
                    .lineLimit(expanded ? nil : 2)
                Text(item.volumeLabel.map { "Saved mix · Volume " + $0 } ?? item.subtitle)
                    .font(.subheadline).foregroundStyle(Color.dim)
            }
            Spacer(minLength: 0)
            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3).foregroundStyle(item.accent)
                    .accessibilityLabel("Active")
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }
}

private struct MixDetail: View {
    let id: String
    let closeLibrary: () -> Void
    @EnvironmentObject private var model: Controller
    @Environment(\.dismiss) private var dismiss
    @State private var updating = false
    @State private var renaming = false
    @State private var deleting = false
    @State private var confirmVolume = false
    @State private var name = ""
    @State private var errorText: String?

    var body: some View {
        if let item = (model.saved + Preset.builtIns).first(where: { $0.id == id }) {
            detail(item)
        }
    }

    private func detail(_ item: Preset) -> some View {
        let active = model.ready && model.activePreset?.id == item.id
        return List {
            Section {
                MixIdentity(item: item, selected: active, expanded: true)
                if item.isPersonal {
                    Button { updating = true } label: {
                        Label("Update with current mix", systemImage: "arrow.triangle.2.circlepath")
                            .frame(minHeight: 34)
                    }
                    .accessibilityIdentifier("preset.edit")
                    .disabled(!model.ready || model.writing)
                }
            }
            .listRowBackground(Color.panel)
            Section {
                if model.ready {
                    MixComparison(before: model.mix, after: item.mix, accent: item.accent)
                } else {
                    Text(item.summary).font(.subheadline).lineSpacing(4)
                }
            } header: {
                Text(model.ready ? "Current → Preset" : "Preset settings")
            } footer: {
                if !model.ready {
                    Text("Reconnect to your soundbar to compare or apply this preset.")
                } else if let volume = item.volumeLabel {
                    Text("This preset includes volume \(volume). You can keep your current volume when you apply it.")
                } else {
                    Text("Input, mute and volume stay as they are.")
                }
            }
            .listRowBackground(Color.panel)
        }
        .scrollContentBackground(.hidden).background(Color.canvas)
        .navigationTitle(model.ready ? "Compare" : "Preset")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if item.isPersonal {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Rename", systemImage: "pencil") { name = item.name; renaming = true }
                        Button("Delete", systemImage: "trash", role: .destructive) { deleting = true }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Manage preset")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                if let volume = item.mix[.volume], volume != model.mix[.volume] {
                    confirmVolume = true
                } else {
                    apply(item, volume: false)
                }
            } label: {
                Text(active ? "Already applied" : "Apply preset")
                    .font(.headline).foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(item.accent)
            .disabled(active || !model.ready || model.writing)
            .accessibilityIdentifier("preset.apply")
            .padding(.horizontal, 20).padding(.vertical, 10)
            .background(.ultraThinMaterial)
        }
        .sheet(isPresented: $updating) { SaveMix(updating: item) }
        .alert("Use saved volume?", isPresented: $confirmVolume) {
            Button("Keep current volume") { apply(item, volume: false) }
            if let volume = item.volumeLabel {
                Button("Use volume \(volume)") { apply(item, volume: true) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The current volume is \(model.number(.volume)).")
        }
        .alert("Rename preset", isPresented: $renaming) {
            TextField("Preset name", text: $name).autocorrectionDisabled()
            Button("Rename") {
                do { try model.rename(item, to: name) }
                catch { errorText = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Delete “\(item.name)”?", isPresented: $deleting) {
            Button("Delete", role: .destructive) {
                do { try model.delete(item); dismiss() }
                catch { errorText = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the saved mix from this iPhone. The current sound won’t change.")
        }
        .alert("Couldn’t edit preset", isPresented: .presenting($errorText), presenting: errorText) { _ in
            Button("OK") {}
        } message: { Text($0) }
    }

    private func apply(_ item: Preset, volume: Bool) {
        guard model.ready, !model.writing else { return }
        model.apply(item, includingVolume: volume)
        closeLibrary()
    }
}

/// Saving always writes a local snapshot. Only the explicit Apply action sends a mix to the bar.
struct SaveMix: View {
    @EnvironmentObject private var model: Controller
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var targetID: String?
    @State private var volume: Bool
    @State private var confirmUpdate = false
    @State private var errorText: String?
    @FocusState private var enteringName: Bool
    private let fixedTarget: Bool

    init(updating item: Preset? = nil) {
        fixedTarget = item != nil
        _targetID = State(initialValue: item?.id)
        _volume = State(initialValue: item?.volumeLabel != nil)
    }

    private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var duplicate: Preset? {
        (model.saved + Preset.builtIns).first { $0.name.localizedCaseInsensitiveCompare(title) == .orderedSame }
    }
    private var target: Preset? { model.saved.first { $0.id == targetID } }
    private var replacing: Bool { targetID != nil }
    private var proposed: Mix {
        model.mix.filter { Setting.presetKeys.contains($0.key) || (volume && $0.key == .volume) }
    }
    private var canSave: Bool {
        guard model.ready, !model.writing else { return false }
        if replacing { return target != nil && target?.mix != proposed }
        return !title.isEmpty && title.count <= 48 && duplicate == nil
    }

    var body: some View {
        NavigationStack {
            Form {
                if !fixedTarget && !model.saved.isEmpty {
                    Picker("Save as", selection: Binding(
                        get: { replacing },
                        set: { update in select(update ? model.suggestedPreset : nil) }
                    )) {
                        Text("New preset").tag(false)
                        Text("Update").tag(true)
                    }
                    .pickerStyle(.segmented).listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                destination
                Section {
                    Toggle("Include volume (\(model.number(.volume)))", isOn: $volume)
                        .accessibilityIdentifier("preset.volume")
                } footer: {
                    Text(volume
                         ? "You can choose whether to restore this volume when you apply the preset."
                         : "Applying this preset will leave the volume alone.")
                }
                .listRowBackground(Color.panel)

                if !model.ready {
                    Text("Reconnect to the soundbar before saving.").foregroundStyle(Color.ember)
                        .listRowBackground(Color.panel)
                } else if let target {
                    Section {
                        if target.mix == proposed {
                            Text("Your current mix already matches this preset.").foregroundStyle(Color.dim)
                        } else {
                            MixComparison(before: target.mix, after: proposed, accent: .ember, changesOnly: true)
                        }
                    } header: {
                        Text("Saved → Current")
                    } footer: {
                        Text("Only the saved mix on this iPhone will change.")
                    }
                    .listRowBackground(Color.panel)
                } else if !replacing {
                    Section("Current mix") {
                        Text(Preset.custom(title, mix: model.mix, includeVolume: volume).summary)
                            .font(.subheadline).lineSpacing(4).foregroundStyle(Color.dim)
                    }
                    .listRowBackground(Color.panel)
                }
            }
            .scrollContentBackground(.hidden).background(Color.canvas)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(replacing ? "Update preset" : "Save mix")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(replacing ? "Update" : "Save") {
                        if replacing { confirmUpdate = true } else { save() }
                    }
                    .disabled(!canSave).accessibilityIdentifier("preset.save")
                }
            }
            .alert("Update “\(target?.name ?? "")”?", isPresented: $confirmUpdate) {
                Button("Update preset") { save() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This replaces its saved settings with the current mix.")
            }
            .alert("Couldn’t save preset", isPresented: .presenting($errorText), presenting: errorText) { _ in
                Button("OK") {}
            } message: { Text($0) }
        }
        .tint(Color.ember).preferredColorScheme(.dark)
    }

    private var destination: some View {
        Section {
            if replacing {
                if let target {
                    if fixedTarget || model.saved.count == 1 {
                        Label(target.name, systemImage: "bookmark.fill").foregroundStyle(Color.ember)
                    } else {
                        Picker("Preset", selection: Binding(
                            get: { target.id },
                            set: { id in select(model.saved.first { $0.id == id }) }
                        )) {
                            ForEach(model.saved) { item in Text(item.name).tag(item.id) }
                        }
                        .pickerStyle(.navigationLink)
                    }
                } else {
                    Text("That preset is no longer available.").foregroundStyle(Color.ember)
                }
            } else {
                TextField("Preset name", text: $name)
                    .textInputAutocapitalization(.words).autocorrectionDisabled()
                    .focused($enteringName).submitLabel(.done)
                    .accessibilityIdentifier("preset.name")
                if let duplicate, duplicate.isPersonal {
                    Button("Update “\(duplicate.name)” instead") { select(duplicate) }
                }
            }
        } footer: {
            if !replacing && title.count > 48 {
                Text("Choose a name with up to 48 characters.").foregroundStyle(Color.ember)
            } else if !replacing && duplicate != nil {
                Text("This name is already in use.").foregroundStyle(Color.ember)
            }
        }
        .listRowBackground(Color.panel)
    }

    private func select(_ item: Preset?) {
        enteringName = false
        targetID = item?.id
        volume = item?.volumeLabel != nil
    }

    private func save() {
        guard canSave else { return }
        do {
            if let target { try model.update(target, volume: volume) }
            else { try model.save(title, volume: volume) }
            dismiss()
        } catch { errorText = error.localizedDescription }
    }
}

private struct MixComparison: View {
    let before: Mix
    let after: Mix
    let accent: Color
    var changesOnly = false

    private var settings: [Setting] {
        ([Setting.eq] + Setting.levels + Setting.modes + [.volume]).filter {
            changesOnly ? before[$0] != after[$0] : after[$0] != nil
        }
    }

    private func label(_ key: Setting, in mix: Mix) -> String {
        switch mix[key] {
        case .text(let text): text
        case .number(let number): key.display(number)
        case nil: "Excluded"
        }
    }

    var body: some View {
        ForEach(settings) { key in
            let changed = before[key] != after[key]
            let old = label(key, in: before)
            let new = label(key, in: after)
            LabeledContent(key.label) {
                HStack(spacing: 8) {
                    if changed {
                        Text(old).foregroundStyle(Color.dim)
                        Image(systemName: "arrow.right").font(.caption2)
                            .foregroundStyle(Color.dim).accessibilityHidden(true)
                    }
                    Text(new).fontWeight(changed ? .semibold : .regular)
                        .foregroundStyle(changed ? accent : .white)
                }
                .monospacedDigit()
            }
            .font(.subheadline)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(key.label)
            .accessibilityValue(changed ? "\(old) to \(new)" : "\(new), unchanged")
        }
    }
}
