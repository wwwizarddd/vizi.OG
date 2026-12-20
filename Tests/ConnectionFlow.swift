
// test.sh builds this file together with Connection.swift so the assertions can
// exercise the sheet's private transitions without publishing test-only APIs.
// No real device engine, network discovery or storage code is linked.
import SwiftUI
import AppKit

extension Color {
    static var panel: Color { .black }
    static var ember: Color { .orange }
    static var mintLight: Color { .mint }
    static var dim: Color { .gray }
}
struct PressStyle: ButtonStyle {
    var tint: Color = .white
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
struct DeviceError: LocalizedError {
    let message: String
    var code: String
    var errorDescription: String? { message }
    init(_ message: String, code: String) { self.message = message; self.code = code }
}
struct Device: Equatable { var ip: String; var auth: String? = nil; var identifier: String? = nil }
@MainActor final class Controller: ObservableObject {
    @Published var device: Device? = nil
    @Published var isOnline = false
    @Published var isDemo = false
    @Published var unreachable = false
    var calls = [Device]()
    var last = ""
    func show(_ msg: String) { last = msg }
    func enterDemo() {}
    func leaveDemo() {}
    func connect(_ device: Device) async throws {
        if device.identifier == "id-old" { precondition(device.auth == "old-secret") }
        if device.identifier == "id-new" { precondition(device.auth == "new-secret") }
        calls.append(device)
        self.device = device
        isOnline = true
    }
}
@MainActor enum SoundbarDiscovery {
    static var answers = [String]()
    static var unavailable = false
    static var router:String? = nil
    static var delay = false
    static func wifiRouter() async -> String? { router }
    static func search() async -> (addresses:[String],unavailable:Bool) {
        let response = (answers, unavailable)
        if delay { try? await Task.sleep(for:.milliseconds(200)) }
        return response
    }
}
@MainActor enum Engine {
    static var probes = [Device]()
    static var networks = [String]()
    static var reported:String? = nil
    static var missed = false
    static var reject = false
    static func call(_ op: String, _ device: Device, extra: [String:Any] = [:]) async throws -> [String:Any] {
        switch op {
        case "probe":
            probes.append(device)
            precondition(device.auth == nil)
            switch device.ip {
            case "10.0.0.1", "10.0.0.11": return ["identifier":"id-old"]
            case "10.0.0.2": return ["identifier":"wrong"]
            case "10.0.0.3":
                precondition(device.identifier == "id-new")
                return ["identifier":"id-new"]
            case "192.168.200.1": return ["identifier":"id-new"]
            case "10.0.0.4": throw DeviceError("Wrong bar", code:"identity")
            case "10.0.0.5":
                try? await Task.sleep(for:.milliseconds(200))
                return ["identifier":"late"]
            default: throw DeviceError("Offline", code:"offline")
            }
        case "pairStart":
            precondition(device.auth == nil && device.identifier == "id-new")
            return ["token":NSNumber(value:Int64(2777777777)), "challenge":NSNumber(value:6)]
        case "pairConfirm":
            precondition(device.identifier == "id-new" && extra["token"] as? Int64 == 2777777777)
            if missed { throw DeviceError("Press +", code:"challenge") }
            return ["auth":"new-secret"]
        case "scan":
            precondition(device.auth == "new-secret")
            return ["networks":networks]
        case "join":
            precondition(device.auth == "new-secret" && extra["password"] as? String == "new-password")
            if reject { throw DeviceError("Try again", code:"device") }
            if let reported { return ["address":reported, "pending":false] }
            return ["pending":true]
        default:
            preconditionFailure("Unknown op \(op)")
        }
    }
}
@main struct Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let controller = Controller()
        let view = NSHostingView(rootView: ConnectionSheet().environmentObject(controller))
        let size = view.fittingSize
        view.setFrameSize(size)
        let window = NSWindow(contentRect: .init(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        window.appearance = NSAppearance(named: .darkAqua)
        view.layoutSubtreeIfNeeded()
        let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: image)
        RunLoop.main.run(until: .now.addingTimeInterval(10))
        print("No task started")
        exit(1)
    }
}

extension ConnectionSheet {
    private func checkFlow() async {
        func wait() async {
            for _ in 0..<50 {
                try? await Task.sleep(for: .milliseconds(12))
                if busy == nil { break }
            }
            check(busy == nil, "Operation stuck")
        }
        func check(_ ok: Bool, _ name:String) {
            if !ok { print("FAIL",name,"step",step,"state",searchState,"problem",problem ?? "-"); exit(2) }
            if !name.hasPrefix("Operation") { print("PASS",name) }
        }
        await wait()
        check(home && searchState == .idle && candidate == nil && model.device == nil,"Idle")
        find(); await wait()
        check(home && searchState == .empty && Engine.probes.isEmpty,"Empty discovery")
        SoundbarDiscovery.unavailable = true
        find(); await wait()
        check(home && searchState == .unavailable,"Unavailable")
        SoundbarDiscovery.unavailable = false
        SoundbarDiscovery.answers = ["10.0.0.9"]
        find(); await wait()
        check(home && searchState == .unreachable,"Sleeping bar")
        SoundbarDiscovery.answers = ["10.0.0.1"]
        find(); await wait()
        check(step == .verified && candidate?.ip == "10.0.0.1" && candidate?.auth == nil,"One result")
        goBack()
        let count = Engine.probes.count
        SoundbarDiscovery.answers = ["10.0.0.1", "10.0.0.2"]
        find(); await wait()
        check(home && searchState == .multiple && discovered.count == 2 && Engine.probes.count == count,"Multiple, no automatic selection")
        verify(discovered[1]); await wait()
        check(candidate?.ip == "10.0.0.2" && step == .verified,"Choose second")
        goBack()
        manual = true
        address = "  10.0.0.1  "
        await wait()
        verify(trimmedAddress); await wait()
        check(candidate?.ip == "10.0.0.1" && step == .verified,"Manual entry")
        goBack()
        SoundbarDiscovery.delay = true
        find()
        try? await Task.sleep(for:.milliseconds(20))
        check(busy != nil && canCancel,"Search cancellable")
        cancelSearch(); await wait()
        check(home && busy == nil && searchJob == nil && searchState == .idle, "Cancel search")
        SoundbarDiscovery.delay = false
        verify("10.0.0.5")
        try? await Task.sleep(for:.milliseconds(20))
        cancelSearch(); await wait()
        check(home && busy == nil && searchJob == nil && candidate == nil, "Cancel slow probe")
        model.device = Device(ip:"10.0.0.1",auth:"old-secret",identifier:"id-old")
        SoundbarDiscovery.answers=[]
        find(); await wait()
        check(step == .verified && candidate?.auth == "old-secret","Fallback to saved bar")
        goBack()
        SoundbarDiscovery.answers=["10.0.0.11"]
        find(); await wait()
        check(step == .verified && candidate?.auth == "old-secret","Same bar at new address")
        goBack()
        reset()
        SoundbarDiscovery.router = "192.168.200.1"
        SoundbarDiscovery.answers = ["192.168.200.1"]
        find(); await wait()
        check(setup && step == .verified, "Already on soundbar setup Wi-Fi")
        SoundbarDiscovery.router = nil
        reset(); setup=true; address=""
        checkRouter(); await wait()
        check(stage == 1 && problem != nil && candidate == nil,"Missing DHCP")
        SoundbarDiscovery.router = "10.0.0.9"
        checkRouter(); await wait()
        check(stage == 1 && problem != nil && candidate == nil,"Ordinary router")
        SoundbarDiscovery.router = "192.168.200.1"
        checkRouter(); await wait()
        check(stage == 2 && step == .verified && candidate?.auth == nil,"Found unpaired bar")
        startPair(candidate!); await wait()
        check(step == .confirm(2777777777, 6), "Physical pairing challenge")
        Engine.missed = true
        finishPair(candidate!,2777777777,6); await wait()
        check(step == .verified && problem != nil && model.calls.isEmpty,"Missed beep")
        Engine.missed = false
        startPair(candidate!); await wait()
        finishPair(candidate!,2777777777,6); await wait()
        check(step == .network && stage == 3 && model.device?.ip == "192.168.200.1","Pair retry")
        scan(candidate!); await wait()
        check(scanned && networks.isEmpty, "Empty Wi-Fi scan")
        Engine.networks = ["Z","Home","Home"]
        scan(candidate!); await wait()
        check(scanned && networks == ["Home","Z"],"Wi-Fi scan retry")
        ssid="Home"; await wait()
        password="old-password"; await wait()
        ssid="Another network"; await wait()
        check(password.isEmpty,"Clear password on SSID change")
        password="new-password"; Engine.reject=true
        join(candidate!); await wait()
        check(password.isEmpty && problem != nil && step == .network,"Rejected Wi-Fi join clears password")
        Engine.reject=false; password="new-password"
        join(candidate!); await wait()
        check(password.isEmpty && step == .reconnect && stage == 4 && note != nil,"Pending join clears password")
        let n = Engine.probes.count
        SoundbarDiscovery.answers = ["192.168.200.1"]
        find(); await wait()
        check(step == .reconnect && searchState == .empty && Engine.probes.count == n,"Filter setup address")
        manual=true; address="192.168.200.1"; await wait()
        verify(trimmedAddress); await wait()
        check(step == .reconnect && problem != nil && Engine.probes.count == n,"Manual setup address rejected")
        SoundbarDiscovery.answers = ["192.168.200.1", "10.0.0.2"]
        find(); await wait()
        check(step == .reconnect && problem != nil && model.calls.count == 1,"Different identity cannot replace pairing")
        verify("10.0.0.4"); await wait()
        check(problem == "Wrong bar" && model.calls.count == 1,"Identity failure from engine")
        goBack()
        check(step == .network && ssid == "Another network" && password.isEmpty && candidate?.auth == "new-secret","Retry Wi-Fi preserving pairing")
        password = "new-password"
        Engine.reported = "10.0.0.3"
        join(candidate!); await wait()
        check(reportedAddress == "10.0.0.3" && note == nil && password.isEmpty,"Reported address after join")
        SoundbarDiscovery.answers = []
        find(); await wait()
        check(model.device?.ip == "10.0.0.3" && model.device?.identifier == "id-new" && model.calls.count == 2 && model.last == "Soundbar reconnected", "Reconnect with pin and no Bonjour")
        print("Simulation complete")
        exit(0)
    }
}
