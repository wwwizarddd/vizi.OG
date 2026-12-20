import SwiftUI
import Observation
import UIKit

/// Temporary pointer positions are UI state only. Keep fractional positions
/// for smooth motion and round to the bar's steps only for labels and commits.
@MainActor @Observable
final class LevelPreview {
    struct Drag {
        let owner: UUID
        let key: Setting
        let position: CGFloat
    }
    private(set) var drag: Drag?

    func move(_ key: Setting, to position: CGFloat, owner: UUID) {
        let limits = key.range
        let bounded = min(CGFloat(limits.upperBound), max(CGFloat(limits.lowerBound), position))
        drag = Drag(owner: owner, key: key, position: bounded)
    }

    func cancel(owner: UUID? = nil) {
        if owner == nil || owner == drag?.owner { drag = nil }
    }
}

@MainActor
final class Controller: ObservableObject {
    @Published private(set) var device: Device?
    @Published private(set) var pendingSetup: PendingSetup?
    @Published private(set) var mix = Mix()
    @Published private(set) var inputs = [String]()
    @Published private(set) var saved = [Preset]()
    @Published private(set) var isDemo = false
    @Published private(set) var isOnline = false
    @Published private(set) var checking = false
    @Published private(set) var writing = false
    @Published private(set) var history: [Mix] = []
    @Published var connectionOpen = false
    @Published var issue: String?
    private(set) var unreachable = false
    @Published var notice: String?
    @Published var confirmBluetooth = false
    @Published var confirmPreset: Preset?
    @Published var confirmVolume: Int?
    private let library: Library
    private var canSave = true
    private var savedKey: String?
    private var pending = Mix()
    private var epoch = 0
    private var noticeJob: Task<Void,Never>?
    private var discoveryDate = Date.distantPast
    @Published private var preferred: String?
    private var lastPersonal: String?
    private var volumeApproved = 30
    // Keep confirmed hardware state separate from the immediately visible
    // target. Only an authenticated snapshot advances this baseline.
    private var confirmedVolume: Int?
    private var collectUntil: ContinuousClock.Instant?
    private var volumeExpires: ContinuousClock.Instant?

    typealias CommandSender = @MainActor (String, Device, [String: Any]) async throws -> [String: Any]
    private let send: CommandSender

    init(library: Library = Library(), demo: Bool = false,
         send: @escaping CommandSender = { try await Engine.call($0, $1, extra: $2) }) {
        self.send = send
        self.library = library
        do { device = try library.loadDevice() }
        catch { issue = "Couldn’t read the saved device. Open Connection to pair again." }
        do { saved = try library.loadPresets() }
        catch { canSave = false; issue = "Couldn’t read Presets.json. Your existing file has been left in place." }
        do {
            pendingSetup = try library.loadSetup()
            connectionOpen = pendingSetup != nil && !demo
        } catch {
            issue = "Couldn’t read the unfinished Wi-Fi setup. Unlock this iPhone and try again."
        }
        savedKey = device?.identifier
        if demo { enterDemo() }
    }

    var ready: Bool { (isOnline || isDemo) && !mix.isEmpty }
    var needsSetup: Bool { device?.auth == nil && !isDemo }
    private func matches(_ preset: Preset) -> Bool {
        let settings = preset.mix
        return !settings.isEmpty && settings.allSatisfy { mix[$0.key] == $0.value }
    }
    var activePreset: Preset? {
        let candidates = (Preset.builtIns + saved).filter(matches)
        return candidates.first { $0.id == preferred } ?? candidates.first
    }
    // Keep the last personal selection available after the first edit breaks the match.
    var suggestedPreset: Preset? {
        saved.first { $0.id == lastPersonal } ?? saved.first(where: matches) ?? saved.first
    }
    private func prefer(_ item: Preset?) {
        if item == nil || item?.isPersonal == true { lastPersonal = item?.id }
        preferred = item?.id
    }

    func start() async {
        if !needsSetup { await refresh() }
        while !Task.isCancelled {
            do { try await Task.sleep(for: .seconds(isOnline ? 13 : 20)) } catch { break }
            if UIApplication.shared.applicationState == .active { await refresh() }
        }
    }

    // Multiple views display rear balance. The view that began the gesture
    // owns cancellation, even if the other copy is removed from the hierarchy.
    let preview = LevelPreview()

    func displayLevel(_ key: Setting) -> CGFloat {
        if let drag = preview.drag, drag.key == key { return drag.position }
        return CGFloat(number(key))
    }

    func displayNumber(_ key: Setting) -> Int { Int(displayLevel(key).rounded()) }

    func finishDrag(owner: UUID, at position: CGFloat) {
        guard let drag = preview.drag, drag.owner == owner else { return }
        preview.cancel(owner: owner)
        let range = drag.key.range
        let n = max(range.lowerBound, min(range.upperBound, Int(position.rounded())))
        change(drag.key, to: .number(n))
    }

    func number(_ key: Setting) -> Int {
        if case let .number(n) = mix[key] { return n }
        return 0
    }
    func text(_ key: Setting) -> String {
        if case let .text(s) = mix[key] { return s }
        return ""
    }
    func enabled(_ key: Setting) -> Bool { text(key) == "On" }

    func show(_ message: String) {
        noticeJob?.cancel()
        notice = message
        noticeJob = Task {
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            notice = nil
        }
    }

    private func adopt(_ snapshot: Snapshot, device source: Device) throws {
        let verified = Device(ip: source.ip, auth: source.auth, identifier: snapshot.identifier)
        if source.identifier != nil && source.identifier != snapshot.identifier {
            throw DeviceError("The soundbar’s identity changed. Verify its address in Connection.", code: "identity")
        }
        if savedKey != verified.identifier || device != verified {
            try library.saveDevice(verified)
            savedKey = verified.identifier
        }
        if device != verified { device = verified }
        if inputs != snapshot.inputs { inputs = snapshot.inputs }
        if case let .number(level) = snapshot.mix[.volume] { confirmedVolume = level }
        let current = snapshot.mix.merging(pending) { _, new in new }
        if mix != current { mix = current }
        unreachable = false
        isOnline = true
        isDemo = false
    }

    func refresh(force: Bool = false) async {
        guard !isDemo, !writing, !checking, !connectionOpen,
              let target = device, target.auth != nil else { return }
        if preview.drag != nil { return }
        checking = true
        let generation = epoch
        defer { checking = false }
        do {
            let snapshot = try await Snapshot(send("read", target, [:]))
            guard epoch == generation, !connectionOpen else { return }
            try adopt(snapshot, device: target)
            issue = nil
        } catch {
            guard epoch == generation, !connectionOpen else { return }
            unreachable = (error as? DeviceError)?.code == "offline"
            preview.cancel()
            isOnline = false
            issue = error.localizedDescription
            let code = (error as? DeviceError)?.code
            guard (code == "offline" || code == "identity" || code == "device"), target.identifier != nil,
                  force || Date().timeIntervalSince(discoveryDate) > 60 else { return }
            discoveryDate = Date()
            for ip in await SoundbarDiscovery.addresses() where ip != target.ip {
                guard epoch == generation, !connectionOpen else { return }
                var candidate = target
                candidate.ip = ip
                // The engine verifies the saved identity before sending AUTH.
                if let found = try? await Snapshot(send("read", candidate, [:])), found.identifier == target.identifier {
                    guard epoch == generation, !connectionOpen else { return }
                    do { try adopt(found, device: candidate); issue = nil; show("Soundbar reconnected") }
                    catch { issue = error.localizedDescription }
                    return
                }
            }
        }
    }

    func connect(_ new: Device) async throws {
        guard !writing, new.auth != nil else { throw DeviceError("Finish pairing before connecting.") }
        epoch += 1
        let snapshot = try await Snapshot(send("read", new, [:]))
        try adopt(snapshot, device: new)
        if let setup = pendingSetup, setup.device.identifier == snapshot.identifier {
            do { try discardSetup() }
            catch { show("Paired, but couldn’t clear the unfinished setup. Discard it in Connection.") }
        }
        issue = nil
        preview.cancel()
        history.removeAll()
        prefer(nil)
        volumeApproved = 30
    }

    func stageSetup(_ device: Device, waitingForHome: Bool = false, reportedAddress: String? = nil) throws {
        guard device.identifier?.isEmpty == false, device.auth?.isEmpty == false,
              SoundbarDiscovery.isLocalIPv4(device.ip) else {
            throw DeviceError("Verify the soundbar and finish pairing first.")
        }
        guard pendingSetup == nil || pendingSetup?.device.identifier == device.identifier else {
            throw DeviceError("Finish or discard the previous Wi-Fi setup first.")
        }
        let address = reportedAddress.flatMap { $0 != device.ip && SoundbarDiscovery.isLocalIPv4($0) ? $0 : nil }
        let item = PendingSetup(device: device, waitingForHome: waitingForHome, reportedAddress: address)
        try library.saveSetup(item)
        pendingSetup = item
    }

    func discardSetup() throws {
        try library.deleteSetup()
        pendingSetup = nil
    }

    func forgetDevice() throws {
        guard !writing else { throw DeviceError("Wait for the soundbar to finish updating.") }
        if let setup = pendingSetup, setup.device.identifier == device?.identifier { try discardSetup() }
        try library.deleteDevice()
        epoch += 1
        device = nil
        savedKey = nil
        pending = [:]
        issue = nil
        isOnline = false
        unreachable = false
        if !isDemo {
            inputs = []
            mix = [:]
            history.removeAll()
            prefer(nil)
            preview.cancel()
        }
        volumeApproved = 30
    }

    func enterDemo() {
        guard !writing else { return }
        epoch += 1
        isDemo = true
        unreachable = false
        isOnline = false
        issue = nil
        mix = .demo
        preview.cancel()
        history.removeAll()
        prefer(nil)
        inputs = ["AUX","Digital","Optical","HDMI","HDMI-ARC","Bluetooth","USB","CAST"]
    }
    func leaveDemo() {
        epoch += 1
        isDemo = false
        isOnline = false
        mix = [:]
        inputs = []
        preview.cancel()
        history.removeAll()
        prefer(nil)
        volumeApproved = 30
        if !connectionOpen { Task { await refresh(force: true) } }
    }

    func change(_ key: Setting, to value: AudioValue, stepping: Bool = false) {
        guard key.accepts(value), ready else { return }
        if key == .input, case .text(let input) = value, !inputs.contains(input) { return }
        if key == .volume && enabled(.mute) && !isDemo {
            show("Unmute the bar to change the volume.")
            return
        }
        if key == .volume, case .number(let n) = value,
           (n > max(volumeApproved, number(.volume)) || n > number(.volume) + 5), !isDemo {
            confirmVolume = n
            return
        }
        enqueue([key:value], stepping: stepping)
    }
    func approveVolume(_ n: Int) {
        guard ready, Setting.volume.range.contains(n) else { return }
        volumeApproved = max(30, n)
        enqueue([.volume:.number(n)])
    }
    func step(_ key: Setting, _ amount: Int) {
        change(key, to: .number(number(key) + amount), stepping: true)
    }
    func toggle(_ key: Setting) {
        change(key, to: .text(enabled(key) ? "Off" : "On"))
    }

    func apply(_ preset: Preset, includingVolume: Bool? = nil) {
        guard ready else { return }
        var changes = preset.mix
        if let volume = changes[.volume], volume != mix[.volume], includingVolume == nil {
            confirmPreset = preset
            return
        }
        if includingVolume != true { changes[.volume] = nil }
        prefer(preset)
        enqueue(changes)
    }
    func reset() {
        var changes = Preset.builtIns[0].mix
        changes[.delay] = .number(0)
        changes[.balance] = .number(0)
        enqueue(changes)
    }
    func undo() {
        guard ready, !writing, let changes = history.popLast() else { return }
        enqueue(changes, record: false)
    }

    private func enqueue(_ values: Mix, record: Bool = true, stepping: Bool = false) {
        guard ready else { return }
        var valid = values.filter { $0.key.accepts($0.value) }
        if valid[.volume] != nil && enabled(.mute) && !isDemo {
            valid[.volume] = nil
            show("Unmute the bar to change the volume.")
        }
        guard valid.contains(where: { mix[$0.key] != $0.value }) else { return }
        // An EQ change may reset trims. Let the engine check *every* field in
        // a recalled mix after applying its modes, including unchanged trims.
        let changes = valid
        if record {
            // Undo never unmutes, increases master volume or changes the source.
            let old = mix.filter { Setting.presetKeys.contains($0.key) && changes[$0.key] != nil }
            if old.contains(where: { changes[$0.key] != $0.value }) {
                history.append(old)
                if history.count > 32 { history.removeFirst() }
            }
        }
        epoch += 1
        mix.merge(changes) { _, new in new }
        guard !isDemo else { return }
        if changes[.mute] != nil {
            // Stop an unfinished volume move. Some bars treat Volume Up as
            // unmute, so never combine these commands in one packet.
            pending[.volume] = nil
            collectUntil = nil
            volumeExpires = nil
            if let confirmedVolume { mix[.volume] = .number(confirmedVolume) }
        }
        if changes[.volume] != nil {
            collectUntil = stepping ? .now + .milliseconds(160) : nil
            volumeExpires = .now + .seconds(10)
        }
        pending.merge(changes) { _, new in new }
        if !writing {
            writing = true
            Task { await flush() }
        }
    }

    // Collect a short burst of taps into one target. Bound the wait so
    // sustained tapping still produces feedback and mute is never starved.
    private func collectVolumeSteps() async {
        let limit = ContinuousClock.now + .milliseconds(400)
        while pending.count == 1, pending[.volume] != nil, let until = collectUntil,
              until > .now, limit > .now {
            do { try await Task.sleep(until: min(limit, until), clock: .continuous) }
            catch { break }
        }
    }

    private func flush() async {
        defer { writing = false }
        guard let target = device else { pending = [:]; return }
        while !pending.isEmpty {
            await collectVolumeSteps()
            if let expiry = volumeExpires, .now >= expiry, pending.removeValue(forKey: .volume) != nil {
                if let confirmedVolume { mix[.volume] = .number(confirmedVolume) }
                show("Volume change timed out. Check the level and try again.")
            }
            guard !pending.isEmpty else { return }
            var changes = pending
            pending = [:]
            if changes[.mute] != nil, let volume = changes.removeValue(forKey: .volume) {
                pending[.volume] = volume // unmute must be confirmed first
            }
            if changes[.volume] != nil { collectUntil = nil }
            let start = confirmedVolume
            var payload: [String: Any] = ["values": changes.json.mapValues(\.raw)]
            if changes[.volume] != nil, let start { payload["volumeFrom"] = start }
            do {
                let response = try await send("write", target, payload)
                let snapshot = try Snapshot(response)
                // Advance only on verified movement. A newer tap supersedes
                // this target. A stuck/partial response never repeats keys.
                if response["volumeProgress"] as? Bool == true,
                   case let .number(goal) = changes[.volume], let start,
                   case let .number(actual) = snapshot.mix[.volume],
                   abs(goal - start) > 4, actual == start + (goal > start ? 4 : -4),
                   snapshot.mix[.mute] == .text("Off"), pending[.volume] == nil,
                   pending[.mute] == nil, pending[.input] == nil, volumeExpires != nil {
                    pending[.volume] = .number(goal)
                }
                try adopt(snapshot, device: target)
                let missed = changes.filter { snapshot.mix[$0.key] != $0.value && pending[$0.key] == nil }
                if missed[.volume] != nil && pending[.mute] == nil {
                    show("The bar reported volume \(number(.volume)). Check the level before adjusting again.")
                } else if !missed.isEmpty && missed[.volume] == nil {
                    show("The bar didn’t accept " + missed.keys.map(\.label).sorted().joined(separator: ", ") + ".")
                }
            } catch {
                let failure = error
                let code = (failure as? DeviceError)?.code
                // Never replay a failed command. A separate, more recent
                // volume target can proceed after a verified fresh read.
                let newerVolume = code == "device" && changes[.volume] != nil ? pending[.volume] : nil
                let queuedMute = pending[.mute] == .text("On")
                pending.removeAll()
                history.removeAll()
                preview.cancel()
                do {
                    let actual = try await Snapshot(send("read", target, [:]))
                    if queuedMute && pending[.mute] == nil {
                        pending[.mute] = .text("On")
                    } else if let newerVolume, pending[.volume] == nil, pending[.mute] == nil,
                              actual.mix[.mute] == .text("Off"), actual.mix[.volume] != newerVolume {
                        pending[.volume] = newerVolume
                    }
                    try adopt(actual, device: target)
                    issue = nil
                    if newerVolume == nil { show(failure.localizedDescription) }
                } catch {
                    pending.removeAll()
                    unreachable = (error as? DeviceError)?.code == "offline"
                    isOnline = false
                    issue = error.localizedDescription
                    return
                }
            }
        }
    }

    func bluetoothPair() {
        guard let target = device, isOnline, !writing, !isDemo else { return }
        writing = true
        epoch += 1
        Task {
            do {
                _ = try await send("bluetooth", target, [:])
                show("Choose the soundbar in your device’s Bluetooth settings.")
            } catch { show(error.localizedDescription) }
            if pending.isEmpty { writing = false } else { await flush() }
        }
    }

    func save(_ name: String, volume: Bool) throws {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSave else { throw DeviceError("Check your Presets.json file before saving a new mix.") }
        guard !title.isEmpty, title.count <= 48, ready, !writing else { throw DeviceError("Use a name with 1 to 48 characters and wait for the bar to finish syncing.") }
        guard !(Preset.builtIns + saved).contains(where: { $0.name.localizedCaseInsensitiveCompare(title) == .orderedSame }) else {
            throw DeviceError("That preset name is already in use.")
        }
        let item = Preset.custom(title, mix: mix, includeVolume: volume)
        let next = [item] + saved
        try library.savePresets(next)
        prefer(item)
        saved = next
        show("Saved “" + title + "”")
    }
    func update(_ item: Preset, volume: Bool) throws {
        guard canSave else { throw DeviceError("Check your Presets.json file before updating a mix.") }
        guard ready, !writing else { throw DeviceError("Wait for the soundbar to finish syncing.") }
        guard item.isPersonal, let index = saved.firstIndex(where: { $0.id == item.id }) else {
            throw DeviceError("Choose an existing personal preset to update.")
        }
        guard try library.loadPresets() == saved else {
            throw DeviceError("Your presets changed on disk. Reopen vizi.OG before updating.")
        }
        var next = saved
        let current = saved[index]
        next[index].values = Preset.custom(current.name, mix: mix, includeVolume: volume, id: current.id).values
        try library.savePresets(next)
        saved = next
        prefer(next[index])
        show("Updated “" + current.name + "”")
    }
    func rename(_ item: Preset, to name: String) throws {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 48 else { throw DeviceError("Choose a name with 1 to 48 characters.") }
        guard !(Preset.builtIns + saved).contains(where: { $0.id != item.id && $0.name.localizedCaseInsensitiveCompare(title) == .orderedSame }) else {
            throw DeviceError("That preset name is already in use.")
        }
        var next = saved
        guard let index = next.firstIndex(where: { $0.id == item.id }) else { return }
        next[index].name = title
        try library.savePresets(next)
        saved = next
    }
    func delete(_ item: Preset) throws {
        let next = saved.filter { $0.id != item.id }
        try library.savePresets(next)
        saved = next
    }
}
