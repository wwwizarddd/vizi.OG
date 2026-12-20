import Foundation

// Offline checks. All files live in a disposable sandbox and no engine process runs.
@main @MainActor
struct ModelTests {
    static func main() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let library = Library(folder: base.appendingPathComponent("current"),
                              legacy: base.appendingPathComponent("legacy"))
        try readback()
        try firstLaunch(in: base.appendingPathComponent("first-launch"))
        try explicitImport(library)
        try starterMixes(library)
        try savedMixes(library)
        try updatingMixes(library)
        try preserveUnreadableLibrary(library)
        print("Model tests passed (offline)")
    }

    static func firstLaunch(in root: URL) throws {
        func launch(_ account: String) -> Controller {
            let home = root.appendingPathComponent(account)
            let library = Library(folder: home.appendingPathComponent("current"),
                                  legacy: home.appendingPathComponent("legacy"))
            let model = Controller(library: library)
            precondition(model.needsSetup && model.device == nil && model.issue == nil)
            precondition(!model.ready && !model.isOnline && !model.isDemo)
            precondition(model.mix.isEmpty && model.inputs.isEmpty && model.activePreset == nil)
            return model
        }

        let first = launch("first")
        precondition(first.saved.isEmpty && first.suggestedPreset == nil)
        precondition(!Preset.builtIns.isEmpty)
        first.enterDemo()
        precondition(first.ready && first.isDemo && !first.isOnline && first.device == nil)
        for preset in Preset.builtIns {
            first.apply(preset)
            precondition(first.activePreset == preset && !preset.isPersonal)
        }
        first.change(.balance, to: .number(-3))
        first.toggle(.mute)
        precondition(first.number(.balance) == -3 && first.enabled(.mute) && !first.writing)
        precondition(first.saved.isEmpty)
        try first.save("My first mix", volume: false)
        let personal = first.saved
        precondition(personal.count == 1 && personal[0].mix[.balance] == .number(-3))

        first.leaveDemo()
        precondition(first.needsSetup && first.device == nil && !first.isDemo && !first.ready)
        precondition(first.mix.isEmpty && first.inputs.isEmpty && first.history.isEmpty)
        precondition(launch("second").saved.isEmpty, "Presets must stay in the user's own library")
        let restarted = launch("first")
        precondition(restarted.saved == personal)
        restarted.enterDemo()
        restarted.apply(personal[0])
        precondition(restarted.number(.balance) == -3 && !restarted.enabled(.mute))
    }

    static func rejected(_ body: () throws -> Void, file: StaticString = #file, line: UInt = #line) {
        do {
            try body()
            preconditionFailure("Expected rejection", file: file, line: line)
        } catch {}
    }

    static func readback() throws {
        var values: [String: Any] = [
            "bass": 3, "treble": -1, "center": 2, "subwoofer": 0, "surround_volume": 1,
            "surround_balance": -12, "av_delay": 8, "volume": 16, "mute": "Off",
            "eq": "Movie", "current_input": "Optical", "surround_sound": "On",
            "truvolume": "Off", "night_mode": "Off", "unknown_field": 0
        ]
        func snapshot() throws -> Snapshot {
            try Snapshot(["values": values, "identifier": "fixture", "inputs": ["Optical", "AUX"]])
        }
        let result = try snapshot()
        precondition(result.mix.count == Setting.allCases.count)
        precondition(result.mix[.balance] == .number(-12) && result.mix[.input] == .text("Optical"))
        precondition(result.identifier == "fixture" && result.inputs == ["Optical", "AUX"])
        for (key, invalid) in [("eq", "Direct" as Any), ("volume", 101), ("center", -13),
                               ("av_delay", 9), ("av_delay", -1), ("mute", 1), ("subwoofer", "1")] {
            let original = values.updateValue(invalid, forKey: key)
            rejected { _ = try snapshot() }
            values[key] = original
        }
        values.removeValue(forKey: "bass")
        rejected { _ = try snapshot() }
        rejected { _ = try Snapshot([:]) }
    }

    static func explicitImport(_ library: Library) throws {
        let profiles = library.legacy.appendingPathComponent("profiles")
        try FileManager.default.createDirectory(at: profiles, withIntermediateDirectories: true)
        let config = library.legacy.appendingPathComponent("config.json")
        let old = Data(#"{"device_ip":"192.0.2.1","auth_token":"fixture"}"#.utf8)
        try old.write(to: config)
        let profile = #"{"name":"Original","values":{"bass":2,"eq":"Direct","mute":"Off","volume":16}}"#
        try Data(profile.utf8).write(to: profiles.appendingPathComponent("original.json"))
        try Data("invalid".utf8).write(to: profiles.appendingPathComponent("broken.json"))
        let fresh = Controller(library: library)
        precondition(fresh.needsSetup && fresh.device == nil && fresh.saved.isEmpty)
        precondition(!FileManager.default.fileExists(atPath: library.folder.path))
        let count = try fresh.importLegacy()
        precondition(count == 1 && fresh.device == nil && fresh.needsSetup)
        let importedDevice = try library.loadDevice()
        precondition(importedDevice == nil, "A profile import must never import pairing credentials")
        let updated = Device(ip: "192.0.2.2", auth: "fixture", identifier: "test")
        try library.saveDevice(updated)
        let loaded = try library.loadDevice()
        let untouched = try Data(contentsOf: config)
        precondition(loaded == updated && untouched == old)
        let deviceFile = library.folder.appendingPathComponent("Device.json")
        let attrs = try FileManager.default.attributesOfItem(atPath: deviceFile.path)
        precondition(attrs[.posixPermissions] as? Int == 0o600)
        let imported = try library.loadPresets()
        precondition(imported.map(\.name) == ["Original"])
        precondition(imported[0].mix == [.bass: .number(2), .volume: .number(16)])
        try library.savePresets([])
        let reloaded = try library.loadPresets()
        precondition(reloaded.isEmpty, "Deleted legacy profiles should stay deleted")
    }

    static func starterMixes(_ library: Library) throws {
        let model = Controller(library: library, demo: true)
        precondition(model.isDemo && model.ready && !model.isOnline)
        precondition(Set(model.mix.keys) == Set(Setting.allCases))
        model.change(.balance, to: .number(2))
        model.undo()
        precondition(model.number(.balance) == 0)
        model.change(.balance, to: .number(4))
        model.change(.delay, to: .number(5))
        model.change(.input, to: .text("AUX"))
        model.toggle(.mute)
        model.step(.volume, -2)
        let original = model.mix
        model.change(.input, to: .text("Unknown"))
        model.change(.bass, to: .number(13))
        precondition(model.mix == original)
        for preset in Preset.builtIns {
            precondition(preset.mix.json == preset.values)
            let before = model.history.count
            model.apply(preset)
            precondition(model.activePreset?.id == preset.id)
            for key in [Setting.volume, .mute, .input, .delay, .balance] {
                precondition(model.mix[key] == original[key])
            }
            if model.history.count > before { model.undo() }
            precondition(model.mix == original)
        }
        model.reset()
        precondition(model.number(.balance) == 0 && model.number(.delay) == 0)
        model.undo()
        precondition(model.mix == original && !model.writing)
    }

    static func savedMixes(_ library: Library) throws {
        let model = Controller(library: library, demo: true)
        model.step(.center, 3)
        try model.save("  TV / speech  ", volume: false)
        rejected { try model.save("tv / SPEECH", volume: false) }
        rejected { try model.save("   ", volume: false) }
        rejected { try model.save(Preset.builtIns[0].name, volume: true) }
        let saved = try library.loadPresets()
        precondition(saved.map(\.name) == ["TV / speech"])
        precondition(Set(saved[0].mix.keys) == Setting.presetKeys)
        try model.save("With volume", volume: true)
        let preset = model.saved[0]
        model.step(.volume, -5)
        model.step(.center, 1)
        let before = model.mix
        model.apply(preset)
        precondition(model.confirmPreset == preset && model.mix == before)
        model.confirmPreset = nil
        model.apply(preset, includingVolume: false)
        precondition(model.number(.center) == 3 && model.mix[.volume] == before[.volume])
        model.apply(preset, includingVolume: true)
        precondition(model.mix[.volume] == preset.mix[.volume])
        model.undo()
        precondition(model.number(.center) == 4 && model.mix[.volume] == preset.mix[.volume])
        try model.delete(preset)
        let existing = model.saved[0]
        try model.rename(existing, to: "  Focus  ")
        precondition(model.saved[0].name == "Focus")
        rejected { try model.rename(existing, to: "Cinema") }
        try model.rename(existing, to: existing.name)
        let reimported = try model.importLegacy()
        precondition(reimported == 1)
        let skipped = try model.importLegacy()
        precondition(skipped == 0)
        try model.delete(model.saved.last!)
        let restored = Controller(library: library, demo: true)
        precondition(restored.saved == saved)
    }

    static func updatingMixes(_ library: Library) throws {
        try library.savePresets([])
        let model = Controller(library: library, demo: true)
        precondition(model.suggestedPreset == nil)
        try model.save("Original", volume: false)
        let original = model.saved[0]
        model.step(.bass, 2)
        try model.save("Second", volume: true)
        let second = model.saved[0]
        precondition(model.suggestedPreset == second)
        let restored = Controller(library: library, demo: true)
        precondition(restored.suggestedPreset == original, "Prefer an exact saved match on launch")
        restored.step(.treble, 1)
        precondition(restored.suggestedPreset == second, "Otherwise default to the first saved preset")

        model.apply(original)
        model.step(.center, 2)
        model.toggle(.mute)
        model.change(.input, to: .text("AUX"))
        precondition(model.suggestedPreset == original && model.activePreset == nil)
        try model.rename(original, to: "Voice")
        let sound = model.mix, undo = model.history
        try model.update(original, volume: true)
        let persisted = try library.loadPresets()
        let updated = persisted[1]
        precondition(persisted == model.saved && persisted.count == 2 && persisted[0] == second)
        precondition(updated.id == original.id && updated.name == "Voice")
        precondition(updated.mix == sound.filter { $0.key != .mute && $0.key != .input })
        precondition(model.mix == sound && model.history == undo && !model.writing)
        precondition(model.suggestedPreset == updated && model.activePreset == updated)
        model.apply(Preset.builtIns[0])
        precondition(model.suggestedPreset == updated)
        try model.update(updated, volume: false)
        precondition(model.saved[1].mix[.volume] == nil && model.saved[1].mix[.center] == .number(0))

        try model.delete(updated)
        rejected { try model.update(updated, volume: false) }
        rejected { try model.update(Preset.builtIns[0], volume: false) }
        precondition(model.saved == [second] && model.suggestedPreset == second)
        rejected { try restored.update(original, volume: false) }
        let after = try library.loadPresets()
        precondition(after == [second], "A stale controller must leave the saved library intact")
    }

    static func preserveUnreadableLibrary(_ library: Library) throws {
        let file = library.folder.appendingPathComponent("Presets.json")
        let corrupt = Data("unreadable".utf8)
        try corrupt.write(to: file)
        let model = Controller(library: library, demo: true)
        rejected { try model.save("New", volume: false) }
        let remaining = try Data(contentsOf: file)
        precondition(remaining == corrupt)
    }
}
