import Foundation

// This executable doubles as a fixture-only helper in a disposable test bundle.
// It exercises the same subprocess pipes and JSON contract as the installed app.
@main
struct ControllerFlow {
    static func standIn() throws {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        let request = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        precondition(request["ip"] as? String == "192.0.2.1" && request["auth"] as? String == "fixture")
        let file = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("fixture.json")
        var mix = (try? JSONSerialization.jsonObject(with: Data(contentsOf: file))) as? [String: Any] ?? Mix.demo.json.mapValues(\.raw)
        var progress = false
        switch request["op"] as? String {
        case "read": break
        case "bluetooth":
            print(#"{"ok":true}"#)
            return
        case "write":
            var values = request["values"] as! [String: Any]
            if let target = values["volume"] as? Int {
                let baseline = mix["volume"] as! Int
                precondition(request["volumeFrom"] as? Int == baseline)
                precondition(values["mute"] == nil)
                let next = baseline + min(4, max(-4, target - baseline))
                values["volume"] = next
                progress = next != target
                // Keep one request in flight long enough to accept new steps.
                Thread.sleep(forTimeInterval: 0.10)
            }
            precondition(request["identifier"] as? String == "fixture-id")
            if values["bass"] as? Int == -9 {
                print(#"{"ok":false,"code":"device","error":"Simulated write failure."}"#)
                return
            }
            if values["eq"] as? String != nil {
                // Some firmware changes the center trim when changing EQ.
                mix["center"] = 7
            }
            mix.merge(values) { _, new in new }
            try JSONSerialization.data(withJSONObject: mix).write(to: file)
        default: preconditionFailure("Unexpected fixture request")
        }
        let result: [String:Any] = ["ok": true, "volumeProgress":progress, "identifier":"fixture-id", "values":mix, "inputs":["Optical","HDMI"]]
        FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: result))
    }

    @MainActor static func main() async throws {
        if CommandLine.arguments.first?.hasSuffix("smartcast") == true {
            try standIn()
            return
        }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let store = Library(folder: temp, legacy: temp.appendingPathComponent("unused"))
        let controller = Controller(library: store)
        try await controller.connect(Device(ip: "192.0.2.1", auth: "fixture"))
        precondition(controller.isOnline && controller.mix == Mix.demo)
        let id = try store.loadDevice()?.identifier
        precondition(id == "fixture-id")
        @MainActor func finish() async throws {
            for _ in 0..<250 where controller.writing { try await Task.sleep(for: .milliseconds(20)) }
            precondition(!controller.writing && controller.isOnline)
        }
        let main = UUID(), popover = UUID()
        let start = controller.mix
        for n in -24...24 {
            controller.preview.move(.center, to: CGFloat(n) / 2, owner: main)
            precondition(controller.displayLevel(.center) == CGFloat(n) / 2)
            precondition(controller.number(.center) == 0 && controller.mix == start)
            precondition(controller.history.isEmpty && !controller.writing)
        }
        controller.finishDrag(owner: main, at: 6.75)
        try await finish()
        precondition(controller.number(.center) == 7 && controller.history.count == 1)
        controller.undo()
        try await finish()
        precondition(controller.mix == start)
        controller.preview.move(.balance, to: -5.8, owner: popover)
        controller.preview.cancel(owner: main)
        precondition(controller.displayNumber(.balance) == -6)
        controller.preview.move(.balance, to: 3.25, owner: popover)
        precondition(controller.displayNumber(.balance) == 3 && controller.number(.balance) == 0)
        controller.preview.cancel(owner: popover)
        controller.finishDrag(owner: popover, at: 3.25)
        precondition(controller.displayNumber(.balance) == 0 && !controller.writing)
        controller.preview.move(.volume, to: 28, owner: main)
        precondition(controller.number(.volume) == 16 && controller.displayNumber(.volume) == 28)
        controller.finishDrag(owner: main, at: 28)
        precondition(controller.displayNumber(.volume) == 16)
        print("Continuous drag preview, release, undo, cancellation and volume confirmation passed (offline)")
        precondition(controller.confirmVolume == 28 && !controller.writing)
        controller.confirmVolume = nil
        controller.approveVolume(28)
        try await finish()
        precondition(controller.number(.volume) == 28)
        controller.change(.volume, to: .number(16))
        try await finish()
        controller.step(.volume, 1)
        try await Task.sleep(for: .milliseconds(215))
        for _ in 0..<5 { controller.step(.volume, 1) }
        precondition(controller.number(.volume) == 22)
        try await finish()
        await controller.refresh(force: true)
        precondition(controller.number(.volume) == 22 && controller.issue == nil)
        controller.step(.volume, -1)
        controller.toggle(.mute)
        try await finish()
        precondition(controller.enabled(.mute) && controller.number(.volume) == 22)
        controller.toggle(.mute)
        try await finish()
        print("Delayed volume, multi-batch approval, newer targets and mute passed (offline)")
        controller.apply(Preset.builtIns[3])
        try await finish()
        precondition(controller.number(.center) == 0 && controller.text(.eq) == "Music")
        controller.change(.input, to: .text("HDMI"))
        controller.toggle(.mute)
        controller.step(.center, 3)
        controller.step(.center, -2)
        try await finish()
        precondition(controller.text(.input) == "HDMI" && controller.enabled(.mute) && controller.number(.center) == 1)
        controller.bluetoothPair()
        controller.step(.treble, 1)
        try await finish()
        precondition(controller.number(.treble) == 2)
        controller.change(.bass, to: .number(-9))
        try await finish()
        precondition(controller.notice == "Simulated write failure." && controller.number(.bass) == 2)
        print("Controller pipe, guard, queue, mode change and error recovery passed (offline)")
    }
}
