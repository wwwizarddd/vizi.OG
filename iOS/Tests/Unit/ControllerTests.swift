import Foundation
import XCTest
@testable import ViziOG

final class ControllerTests: XCTestCase {
    // Every test gets a unique folder and Keychain account, including tests that
    // only read. No test starts a controller's polling loop or contacts a bar.
    private func makeLibrary() throws -> Library {
        let account = "ControllerTests-" + UUID().uuidString
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(account, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let library = Library(folder: folder, account: account)
        addTeardownBlock {
            defer { try? FileManager.default.removeItem(at: folder) }
            try library.deleteSetup()
            try library.deleteDevice()
        }
        return library
    }

    /// Holds the first reply long enough to inject taps during a write.
    /// Every response goes through the controller's normal Snapshot checks.
    @MainActor
    private final class VolumeBar {
        enum FirstReply { case confirmed, stale, failed }
        let device = Device(ip: "192.0.2.8", auth: "fixture-token", identifier: "fixture-bar")
        var mix = Mix.demo
        var writes: [Int] = []
        var starts: [Int] = []
        var reportedLevels: [Int] = []
        var reads = 0
        var firstReply = FirstReply.confirmed
        var duringFirstWrite: (() -> Void)?

        func send(_ op: String, _ target: Device, _ extra: [String: Any]) async throws -> [String: Any] {
            XCTAssertEqual(target, device)
            var progress = false
            switch op {
            case "read": reads += 1
            case "write":
                let values = try XCTUnwrap(extra["values"] as? [String: Any])
                let level = try XCTUnwrap(values["volume"] as? Int)
                let start = try XCTUnwrap(extra["volumeFrom"] as? Int)
                XCTAssertTrue((0...31).contains(level))
                XCTAssertEqual(mix[.volume], .number(start))
                starts.append(start)
                writes.append(level)
                if writes.count == 1 {
                    try await Task.sleep(for: .milliseconds(25))
                    duringFirstWrite?()
                    duringFirstWrite = nil
                    switch firstReply {
                    case .confirmed: mix[.volume] = .number(level)
                    case .stale: break
                    case .failed: throw DeviceError("Unconfirmed volume", code: "device")
                    }
                } else {
                    mix[.volume] = .number(level)
                }
                if !reportedLevels.isEmpty {
                    let actual = reportedLevels.removeFirst()
                    mix[.volume] = .number(actual)
                    progress = abs(level - start) > 4 && actual == start + (level > start ? 4 : -4)
                }
            default: throw DeviceError("Unexpected operation \(op)")
            }
            var response: [String: Any] = ["ok": true, "identifier": "fixture-bar", "inputs": ["Optical"],
                                           "values": mix.json.mapValues(\.raw)]
            if progress { response["volumeProgress"] = true }
            return response
        }
    }

    @MainActor
    private func waitForVolume(_ model: Controller, _ bar: VolumeBar, count: Int) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while (bar.writes.count < count || model.writing) && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(model.writing)
        XCTAssertTrue(model.isOnline)
    }

    @MainActor
    func testRapidVolumeTapsCommitOneAbsoluteTarget() async throws {
        let bar = VolumeBar()
        let model = Controller(library: try makeLibrary(), send: bar.send)
        try await model.connect(bar.device)
        for expected in 17...19 {
            model.step(.volume, 1)
            XCTAssertEqual(model.displayNumber(.volume), expected)
            try await Task.sleep(for: .milliseconds(15))
        }
        try await waitForVolume(model, bar, count: 1)
        XCTAssertEqual(bar.writes, [19])
        await model.refresh(force: true)
        XCTAssertEqual(model.number(.volume), 19)
        XCTAssertTrue(model.history.isEmpty)
    }

    @MainActor
    func testNewerVolumeSurvivesStaleReadbackOrFailedFirstWrite() async throws {
        for reply in [VolumeBar.FirstReply.stale, .failed] {
            let bar = VolumeBar()
            bar.firstReply = reply
            let model = Controller(library: try makeLibrary(), send: bar.send)
            try await model.connect(bar.device)
            bar.duringFirstWrite = {
                XCTAssertTrue(model.writing)
                for delta in [1, 1, 1, -1] { model.step(.volume, delta) }
                XCTAssertEqual(model.displayNumber(.volume), 19)
            }
            model.step(.volume, 1)
            try await waitForVolume(model, bar, count: 2)
            XCTAssertEqual(bar.writes, [17, 19], "Only the newer target should follow \(reply)")
            if reply == .failed { XCTAssertGreaterThanOrEqual(bar.reads, 2) }
            XCTAssertEqual(model.number(.volume), 19)
            XCTAssertEqual(bar.mix[.volume], .number(19))
            XCTAssertNil(model.issue)
        }
    }

    @MainActor
    func testLargeVolumeDragCanBeCancelledThenApprovedOnce() async throws {
        let bar = VolumeBar()
        let model = Controller(library: try makeLibrary(), send: bar.send)
        try await model.connect(bar.device)
        let owner = UUID()
        for target in [27, 28] {
            model.preview.move(.volume, to: CGFloat(target), owner: owner)
            model.finishDrag(owner: owner, at: CGFloat(target))
            XCTAssertEqual(model.confirmVolume, target)
            XCTAssertEqual(model.number(.volume), 16)
            XCTAssertFalse(model.writing)
            XCTAssertTrue(bar.writes.isEmpty)
            model.confirmVolume = nil
            if target == 28 { model.approveVolume(target) }
        }
        XCTAssertEqual(model.displayNumber(.volume), 28)
        try await waitForVolume(model, bar, count: 1)
        await model.refresh(force: true)
        XCTAssertEqual(bar.writes, [28])
        XCTAssertEqual(model.number(.volume), 28)
        XCTAssertNil(model.confirmVolume)
    }

    @MainActor
    func testUnconfirmedVolumeIncreaseIsReadBackWithoutReplayingIt() async throws {
        let bar = VolumeBar()
        bar.firstReply = .failed
        let model = Controller(library: try makeLibrary(), send: bar.send)
        try await model.connect(bar.device)
        model.change(.volume, to: .number(28))
        let approved = try XCTUnwrap(model.confirmVolume)
        model.confirmVolume = nil
        model.approveVolume(approved)
        try await waitForVolume(model, bar, count: 1)
        XCTAssertEqual(bar.writes, [28])
        XCTAssertGreaterThanOrEqual(bar.reads, 2)
        XCTAssertEqual(model.number(.volume), 16)
    }

    @MainActor
    func testVolumeProgressUsesConfirmedLevelsAndStopsAtTheTargetOrMismatch() async throws {
        for levels in [[20, 24, 27], [20, 21]] {
            let bar = VolumeBar()
            bar.reportedLevels = levels
            let model = Controller(library: try makeLibrary(), send: bar.send)
            try await model.connect(bar.device)
            model.approveVolume(27)
            try await waitForVolume(model, bar, count: levels.count)
            XCTAssertEqual(bar.writes, Array(repeating: 27, count: levels.count))
            XCTAssertEqual(bar.starts, [16] + levels.dropLast())
            XCTAssertEqual(model.number(.volume), levels.last)
            XCTAssertEqual(model.notice != nil, levels.last != 27)
        }
    }

    @MainActor
    func testNewSliderTargetReplacesUnfinishedVolumeIncrease() async throws {
        let bar = VolumeBar()
        bar.reportedLevels = [20, 18]
        let model = Controller(library: try makeLibrary(), send: bar.send)
        try await model.connect(bar.device)
        bar.duringFirstWrite = {
            let owner = UUID()
            model.preview.move(.volume, to: 18, owner: owner)
            model.finishDrag(owner: owner, at: 18)
        }
        model.approveVolume(27)
        try await waitForVolume(model, bar, count: 2)
        XCTAssertEqual(bar.writes, [27, 18])
        XCTAssertEqual(bar.starts, [16, 20])
        XCTAssertEqual(model.number(.volume), 18)
        XCTAssertNil(model.confirmVolume)
    }

    @MainActor
    func testFirstLaunchAndLeavingDemo() async throws {
        let library = try makeLibrary()
        let model = Controller(library: library)
        XCTAssertTrue(model.needsSetup)
        XCTAssertNil(model.issue)
        XCTAssertNil(model.device)
        XCTAssertNil(model.activePreset)
        XCTAssertNil(model.suggestedPreset)
        XCTAssertFalse(model.ready)
        XCTAssertTrue(model.inputs.isEmpty)
        model.change(.bass, to: .number(2))
        model.apply(Preset.builtIns[0])
        XCTAssertThrowsError(try model.save("Offline", volume: false))
        XCTAssertTrue(model.mix.isEmpty)
        XCTAssertTrue(model.history.isEmpty)
        XCTAssertFalse(model.writing)

        model.enterDemo()
        XCTAssertTrue(model.ready)
        XCTAssertTrue(model.isDemo)
        XCTAssertFalse(model.needsSetup)
        XCTAssertFalse(model.isOnline)
        XCTAssertEqual(Set(model.mix.keys), Set(Setting.allCases))
        model.step(.balance, -3)
        try model.save("Sofa", volume: false)
        model.preview.move(.rear, to: 4, owner: UUID())
        model.leaveDemo()
        XCTAssertTrue(model.needsSetup)
        XCTAssertFalse(model.ready)
        XCTAssertTrue(model.mix.isEmpty)
        XCTAssertTrue(model.inputs.isEmpty)
        XCTAssertTrue(model.history.isEmpty)
        XCTAssertNil(model.preview.drag)
        XCTAssertNil(try library.loadDevice())
        let reopened = Controller(library: library)
        XCTAssertEqual(reopened.saved, model.saved)
        XCTAssertEqual(reopened.saved.first?.mix[.balance], .number(-3))
        XCTAssertTrue(reopened.needsSetup)
    }

    @MainActor
    func testOnlyCurrentDragOwnerCanCommitOrCancel() async throws {
        let model = Controller(library: try makeLibrary(), demo: true)
        let first = UUID(), second = UUID()
        let initial = model.mix
        model.preview.move(.balance, to: 1.25, owner: first)
        model.preview.move(.balance, to: -2.75, owner: second)
        model.preview.cancel(owner: first)
        model.finishDrag(owner: first, at: 9)
        XCTAssertEqual(model.preview.drag?.owner, second)
        XCTAssertEqual(model.displayLevel(.balance), -2.75)
        XCTAssertEqual(model.displayNumber(.balance), -3)
        XCTAssertEqual(model.displayLevel(.rear), 0)
        XCTAssertEqual(model.mix, initial)
        XCTAssertTrue(model.history.isEmpty)

        model.finishDrag(owner: second, at: -3.75)
        model.finishDrag(owner: second, at: 5)
        XCTAssertNil(model.preview.drag)
        XCTAssertEqual(model.number(.balance), -4)
        XCTAssertEqual(model.history.count, 1)
        model.undo()
        XCTAssertEqual(model.mix, initial)
    }

    @MainActor
    func testPreviewAndCommitClampToEachSettingsRange() async throws {
        let model = Controller(library: try makeLibrary(), demo: true)
        let owner = UUID()
        model.preview.move(.delay, to: -4, owner: owner)
        XCTAssertEqual(model.displayLevel(.delay), 0)
        model.preview.move(.delay, to: 30, owner: owner)
        XCTAssertEqual(model.displayLevel(.delay), 8)
        model.preview.cancel(owner: owner)
        XCTAssertEqual(model.displayLevel(.delay), 0)
        XCTAssertTrue(model.history.isEmpty)
        model.preview.move(.bass, to: -45, owner: owner)
        model.finishDrag(owner: owner, at: -45)
        XCTAssertEqual(model.number(.bass), -12)
        model.preview.move(.delay, to: 30, owner: owner)
        model.finishDrag(owner: owner, at: 30)
        XCTAssertEqual(model.number(.delay), 8)
    }

    @MainActor
    func testBuiltInsPreserveRoomAndPlaybackSettingsAndUndoAsOneEdit() async throws {
        let model = Controller(library: try makeLibrary(), demo: true)
        model.change(.balance, to: .number(4))
        model.change(.delay, to: .number(5))
        model.change(.input, to: .text("AUX"))
        model.toggle(.mute)
        model.step(.volume, -2)
        model.step(.bass, 7)
        let original = model.mix
        let history = model.history
        for preset in Preset.builtIns {
            XCTAssertEqual(preset.mix.json, preset.values)
            model.apply(preset)
            XCTAssertEqual(model.activePreset, preset)
            XCTAssertNil(model.confirmPreset)
            for key in [Setting.volume, .mute, .input, .delay, .balance] {
                XCTAssertEqual(model.mix[key], original[key], "\(preset.name) changed \(key.label)")
            }
            XCTAssertEqual(model.history.count, history.count + 1)
            model.undo()
            XCTAssertEqual(model.mix, original)
            XCTAssertEqual(model.history, history)
        }
        model.reset()
        XCTAssertEqual(model.number(.delay), 0)
        XCTAssertEqual(model.number(.balance), 0)
        model.undo()
        XCTAssertEqual(model.mix, original)
        XCTAssertFalse(model.writing)
    }

    @MainActor
    func testSavedVolumeNeedsAChoiceAndUndoNeverRestoresPlayback() async throws {
        let model = Controller(library: try makeLibrary(), demo: true)
        model.step(.center, 3)
        try model.save("TV", volume: true)
        let preset = try XCTUnwrap(model.saved.first)
        XCTAssertNil(preset.mix[.mute])
        XCTAssertNil(preset.mix[.input])
        XCTAssertEqual(preset.mix[.volume], .number(16))
        model.step(.volume, -5)
        model.step(.center, 1)
        model.change(.input, to: .text("AUX"))
        model.toggle(.mute)
        let before = model.mix
        let history = model.history
        model.apply(preset)
        XCTAssertEqual(model.confirmPreset, preset)
        XCTAssertEqual(model.mix, before)
        XCTAssertEqual(model.history, history)

        model.confirmPreset = nil
        model.apply(preset, includingVolume: false)
        XCTAssertEqual(model.number(.center), 3)
        XCTAssertEqual(model.mix[.volume], before[.volume])
        model.apply(preset, includingVolume: true)
        XCTAssertEqual(model.activePreset, preset)
        model.undo()
        XCTAssertEqual(model.number(.center), 4)
        XCTAssertEqual(model.mix[.volume], preset.mix[.volume])
        XCTAssertEqual(model.text(.input), "AUX")
        XCTAssertTrue(model.enabled(.mute))
    }

    @MainActor
    func testNamesAreUniqueAndUpdatesPreserveIdentityOrderAndSound() async throws {
        let library = try makeLibrary()
        let model = Controller(library: library, demo: true)
        try model.save("  Original  ", volume: false)
        let original = try XCTUnwrap(model.saved.first)
        XCTAssertEqual(original.name, "Original")
        XCTAssertEqual(Set(original.mix.keys), Setting.presetKeys)
        for invalid in ["  ", " ORIGINAL ", String(repeating: "a", count: 49), Preset.builtIns[0].name] {
            XCTAssertThrowsError(try model.save(invalid, volume: false))
        }
        model.step(.bass, 2)
        try model.save("Second", volume: true)
        let second = try XCTUnwrap(model.saved.first)
        XCTAssertThrowsError(try model.rename(original, to: "second"))
        XCTAssertEqual(model.suggestedPreset, second)
        XCTAssertEqual(Controller(library: library, demo: true).suggestedPreset, original)
        model.apply(original)
        model.step(.center, 2)
        model.toggle(.mute)
        model.change(.input, to: .text("AUX"))
        XCTAssertEqual(model.suggestedPreset, original)
        XCTAssertNil(model.activePreset)

        try model.rename(original, to: " Voice ")
        let sound = model.mix, history = model.history
        try model.update(original, volume: true)
        let updated = try XCTUnwrap(model.saved.last)
        XCTAssertEqual(updated.name, "Voice")
        XCTAssertEqual(updated.id, original.id)
        XCTAssertEqual(updated.mix, sound.filter { $0.key != .mute && $0.key != .input })
        XCTAssertEqual(try library.loadPresets(), [second, updated])
        XCTAssertEqual(model.activePreset, updated)
        XCTAssertEqual(model.mix, sound)
        XCTAssertEqual(model.history, history)
        XCTAssertFalse(model.writing)

        model.apply(Preset.builtIns[0])
        XCTAssertEqual(model.suggestedPreset, updated)
        try model.update(updated, volume: false)
        XCTAssertNil(model.saved.last?.mix[.volume])
        try model.delete(updated)
        XCTAssertThrowsError(try model.update(updated, volume: false))
        XCTAssertThrowsError(try model.update(Preset.builtIns[0], volume: true))
        XCTAssertEqual(Controller(library: library).saved, [second])
    }

    @MainActor
    func testStaleUpdateDoesNotOverwriteAnotherEdit() async throws {
        let library = try makeLibrary()
        let first = Controller(library: library, demo: true)
        try first.save("Movie", volume: false)
        let original = try XCTUnwrap(first.saved.first)
        let other = Controller(library: library, demo: true)
        try other.rename(original, to: "Family movie")
        first.step(.bass, -1)
        XCTAssertThrowsError(try first.update(original, volume: true))
        XCTAssertEqual(first.saved, [original])
        XCTAssertEqual(try library.loadPresets(), other.saved)
    }

    @MainActor
    func testUnreadablePresetFileIsPreserved() async throws {
        let library = try makeLibrary()
        let url = library.folder.appendingPathComponent("Presets.json")
        let broken = Data(#"[{"name":"truncated""#.utf8)
        try broken.write(to: url)
        XCTAssertThrowsError(try library.loadPresets())
        let model = Controller(library: library)
        XCTAssertNotNil(model.issue)
        model.enterDemo()
        XCTAssertThrowsError(try model.save("Movie", volume: false))
        XCTAssertTrue(model.saved.isEmpty)
        XCTAssertEqual(try Data(contentsOf: url), broken)
    }

    @MainActor
    func testKeychainPairingIsIsolatedAndForgettingKeepsPresets() async throws {
        let library = try makeLibrary()
        let other = try makeLibrary()
        let paired = Device(ip: "192.0.2.1", auth: "fixture-token", identifier: "fixture-bar")
        XCTAssertNil(try library.loadDevice())
        try library.saveDevice(paired)
        XCTAssertEqual(try library.loadDevice(), paired)
        XCTAssertNil(try other.loadDevice())
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: library.folder.path).isEmpty)

        var moved = paired
        moved.ip = "192.0.2.2"
        try library.saveDevice(moved)
        XCTAssertThrowsError(try library.saveDevice(Device(ip: moved.ip, auth: "", identifier: "unknown")))
        XCTAssertThrowsError(try library.saveDevice(Device(ip: moved.ip, auth: "incomplete")))
        let preset = Preset.custom("Desk", mix: .demo, includeVolume: false)
        try library.savePresets([preset])
        let model = Controller(library: library)
        XCTAssertEqual(model.device, moved)
        XCTAssertFalse(model.needsSetup)
        XCTAssertFalse(model.ready)
        try model.forgetDevice()
        XCTAssertTrue(model.needsSetup)
        XCTAssertNil(model.device)
        XCTAssertNil(try library.loadDevice())
        XCTAssertEqual(try library.loadPresets(), [preset])
        XCTAssertEqual(model.saved, [preset])
    }

    @MainActor
    func testInvalidValuesAndUnsupportedSourcesAreIgnored() async throws {
        let model = Controller(library: try makeLibrary(), demo: true)
        let initial = model.mix
        model.change(.input, to: .text("Unavailable"))
        model.change(.bass, to: .number(13))
        model.change(.volume, to: .number(-1))
        model.change(.night, to: .text("Auto"))
        model.change(.delay, to: .text("1"))
        XCTAssertEqual(model.mix, initial)
        XCTAssertTrue(model.history.isEmpty)
        var malformed = Preset.custom("Old", mix: [:], includeVolume: false)
        malformed.values = ["center": .number(3), "bass": .number(-13), "unknown": .number(4),
                            "mute": .text("On"), "current_input": .text("AUX"), "volume": .number(101)]
        XCTAssertEqual(malformed.mix, [.center: .number(3)])
        model.apply(malformed)
        XCTAssertNil(model.confirmPreset)
        XCTAssertEqual(model.mix, initial.merging([.center: .number(3)]) { _, new in new })
    }

    func testSnapshotRejectsMalformedAndIncompleteReadback() throws {
        var values = Mix.demo.json.mapValues(\.raw)
        values["future_field"] = 1
        func read(_ id: String = "fixture") throws -> Snapshot {
            try Snapshot(["identifier": id, "values": values, "inputs": ["Optical", "AUX"]])
        }
        let result = try read()
        XCTAssertEqual(result.mix, .demo)
        XCTAssertEqual(result.inputs, ["Optical", "AUX"])
        XCTAssertEqual(result.identifier, "fixture")
        XCTAssertThrowsError(try read(""))
        let invalid: [(String, Any)] = [("eq", "Direct"), ("volume", 101), ("center", -13),
                                       ("av_delay", 9), ("av_delay", -1), ("mute", 1), ("subwoofer", "1")]
        for (key, value) in invalid {
            let saved = values.updateValue(value, forKey: key)
            XCTAssertThrowsError(try read(), "Accepted invalid \(key)")
            values[key] = saved
        }
        values.removeValue(forKey: "bass")
        XCTAssertThrowsError(try read())
        XCTAssertThrowsError(try Snapshot([:]))
    }

    @MainActor
    func testStagedSetupRecoversWithoutOverwritingAPreviousPairing() async throws {
        let library = try makeLibrary()
        let original = Device(ip: "10.0.0.2", auth: "original", identifier: "previous")
        let temporary = Device(ip: "192.168.0.1", auth: "new", identifier: "next")
        try library.saveDevice(original)
        let model = Controller(library: library)
        XCTAssertThrowsError(try model.stageSetup(Device(ip: "192.168.0.1")))
        try model.stageSetup(temporary)
        XCTAssertEqual(try library.loadDevice(), original)
        XCTAssertEqual(Controller(library: library).pendingSetup?.device, temporary)
        XCTAssertThrowsError(try model.stageSetup(original))
        try model.stageSetup(temporary, waitingForHome: true, reportedAddress: "192.168.0.1")
        XCTAssertNil(model.pendingSetup?.reportedAddress)
        try model.stageSetup(temporary, waitingForHome: true, reportedAddress: "10.0.0.23")
        let resumed = Controller(library: library)
        XCTAssertTrue(resumed.connectionOpen)
        XCTAssertTrue(resumed.pendingSetup?.waitingForHome == true)
        XCTAssertEqual(resumed.pendingSetup?.reportedAddress, "10.0.0.23")
        XCTAssertEqual(resumed.device, original)
        try resumed.discardSetup()
        XCTAssertNil(try library.loadSetup())
        XCTAssertEqual(try library.loadDevice(), original)
        try resumed.stageSetup(original)
        try resumed.forgetDevice()
        XCTAssertNil(try library.loadSetup())
        XCTAssertNil(try library.loadDevice())
    }

    @MainActor
    func testEngineRejectsPublicAddressesAndUnverifiedTargetsBeforeNetworking() async {
        for target in [Device(ip: "192.0.2.1"), Device(ip: "10.0.0.1", auth: "fixture")] {
            do {
                _ = try await Engine.call("read", target)
                XCTFail("Expected the embedded engine to reject this address or pairing")
            } catch let failure as DeviceError {
                XCTAssertEqual(failure.code, "invalid")
            } catch { XCTFail(error.localizedDescription) }
        }
    }
}
