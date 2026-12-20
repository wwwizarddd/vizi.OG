import SwiftUI
import AppKit

/// Discovery can only suggest a device. Pairing and Wi-Fi changes always
/// require an explicit action after checking the soundbar's identity.
@MainActor
struct ConnectionSheet: View {
    @EnvironmentObject private var model: Controller
    @Environment(\.dismiss) private var dismiss

    private enum Step: Equatable {
        case locate, verified, confirm(Int64, Int), network, reconnect
    }
    private enum DiscoveryState {
        case idle, empty, unavailable, unreachable, multiple
        var missed: Bool { self == .empty || self == .unavailable || self == .unreachable }
    }
    @State private var step: Step = .locate
    @State private var setup = false
    @State private var searchState: DiscoveryState = .idle
    @State private var address = ""
    @State private var reportedAddress: String?
    @State private var manual = false
    @State private var setupHelp = false
    @State private var discovered: [String] = []
    @State private var candidate: Device?
    @State private var ssid = ""
    @State private var networks: [String] = []
    @State private var scanned = false
    @State private var password = ""
    @State private var confirmJoin = false
    @State private var busy: String?
    @State private var searchJob: Task<Void, Never>?
    @State private var problem: String?
    @State private var note: String?

    private var home: Bool { step == .locate && !setup }
    private var canCancel: Bool { busy == nil || searchJob != nil }
    private var stage: Int {
        switch step {
        case .locate: 1
        case .verified, .confirm: 2
        case .network: 3
        case .reconnect: 4
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            Group {
                switch step {
                case .locate where setup:
                    temporaryNetwork
                    addressForm
                case .locate:
                    if searchState.missed { noBar }
                    else if searchState == .multiple { choices }
                    else { welcome }
                    if !searchState.missed && searchState != .multiple && model.isOnline {
                        savedBar
                    }
                    chooseSetup
                    addressForm
                case .verified, .confirm:
                    if let candidate { pairing(candidate) }
                case .network:
                    if let candidate { wifi(candidate) }
                case .reconnect:
                    reconnect
                    addressForm
                }
            }.disabled(busy != nil)

            if let busy {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(busy).foregroundStyle(.secondary)
                    if searchJob != nil {
                        Spacer()
                        Button("Stop search") { cancelSearch() }.buttonStyle(.plain).foregroundStyle(Color.ember)
                    }
                }
            } else if let problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.ember).fixedSize(horizontal: false, vertical: true)
            } else if let note {
                Text(note).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                if home {
                    Button(model.isDemo ? "Leave preview" : "Preview offline") {
                        dismiss()
                        if model.isDemo { model.leaveDemo() } else { model.enterDemo() }
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                        .help("Explore the controls without sending anything to a soundbar.")
                } else {
                    Button { goBack() } label: {
                        Label(step == .reconnect ? "Retry Wi-Fi setup" : "Back", systemImage: "chevron.left")
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
                Spacer()
                actions
            }.disabled(busy != nil)
        }
        .font(.system(size: 13))
        .padding(25)
        .frame(width: 512, alignment: .topLeading)
        .background(Color.panel)
        .preferredColorScheme(.dark)
        .tint(Color.ember)
        .interactiveDismissDisabled(!canCancel)
        .onAppear {
            reset()
            if model.unreachable && !model.isDemo { searchState = .unreachable }
        }
        .onDisappear { cancelSearch(); password = "" }
        #if CONNECTION_TESTS
        .task { await checkFlow() }
        #endif
        .alert("Join “\(ssid)”?", isPresented: $confirmJoin) {
            Button("Cancel", role: .cancel) { }
            Button("Join network") { if let candidate { join(candidate) } }
        } message: {
            Text("The soundbar will receive the Wi-Fi name and password. Its setup network may disappear. You’ll switch this Mac back to “\(ssid)” next.")
        }
    }

    private var header: some View {
        HStack(spacing: 13) {
            let ready = home && model.isOnline && searchState == .idle
            let color: Color = ready ? .mintLight : .ember
            Image(systemName: ready ? "checkmark.circle" : searchState.missed ? "wifi.exclamationmark" : "wifi")
                .font(.system(size: 20, weight: .medium)).foregroundStyle(color)
                .frame(width: 40, height: 40)
                .background(color.opacity(0.11), in: .rect(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 3) {
                Text(setup ? "Wi-Fi setup" : "Connection").font(.system(size: 21, weight: .semibold))
                Text(status).font(.system(size: 12)).foregroundStyle(ready ? color : .dim)
            }
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 22)).symbolRenderingMode(.hierarchical)
            }.buttonStyle(.plain).foregroundStyle(.secondary)
                .keyboardShortcut(.cancelAction).accessibilityLabel("Close").disabled(!canCancel)
        }
    }
    private var status: String {
        if setup {
            let stages = ["Join the soundbar", "Pair this Mac", "Choose home Wi-Fi", "Reconnect"]
            return "Step \(stage) of 4   ·   " + stages[stage - 1]
        }
        if step != .locate { return "SB3851-D0   ·   Pair this Mac" }
        if model.isDemo { return "Offline preview" }
        if model.isOnline && searchState == .idle { return "Connected   ·   SB3851-D0" }
        if model.device?.auth != nil { return "Saved soundbar   ·   SB3851-D0" }
        return "Vizio SB3851-D0"
    }
    private func blurb(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 17, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            Text(body).lineSpacing(2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var welcome: some View {
        if !model.isOnline {
            blurb("Let’s find your soundbar", "Turn the bar on and connect your Mac to your usual home network. If macOS asks for Local Network access, choose Allow.")
            Text("If you’re unsure, start with “Find my soundbar”.")
                .foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var savedBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your soundbar is ready").font(.system(size: 17, weight: .semibold))
            HStack {
                Text(model.device?.ip ?? "").monospacedDigit().foregroundStyle(Color.dim)
                    .textSelection(.enabled)
                Spacer()
                Button("Pair again…") {
                    if let ip = model.device?.ip { verify(ip) }
                }.help("Use this if the soundbar no longer accepts changes.")
            }
        }.padding(15).background(.white.opacity(0.045), in: .rect(cornerRadius: 12))
    }

    private var chooseSetup: some View {
        Button {
            reset()
            setup = true
            address = ""
        } label: {
            HStack(spacing: 13) {
                Image(systemName: "wifi").foregroundStyle(Color.ember).font(.system(size: 18))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Set up Wi-Fi").fontWeight(.semibold)
                    Text("Start here after a reset, if you changed routers or if the bar has never been on your Wi-Fi.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Color.dim)
            }.padding(14).background(.white.opacity(0.05), in: .rect(cornerRadius: 11))
        }.buttonStyle(PressStyle())
    }

    private var noBar: some View {
        VStack(alignment: .leading, spacing: 13) {
            blurb(searchState == .unavailable ? "Local network search is unavailable" : "No soundbar found",
                  model.device?.auth != nil
                  ? "Your pairing is still saved. Try these checks before pairing again."
                  : "If you’re connecting the bar to Wi-Fi for the first time, choose “Set up Wi-Fi” below. Otherwise, try these checks.")
            check("power", "Turn on the soundbar and wait a few seconds.")
            check("wifi", "Check that both devices are on the same home network. Avoid guest Wi-Fi.")
            check("lock.shield", "In Privacy & Security → Local Network, allow vizi.OG to find devices.")
            HStack(spacing: 10) {
                wifiSettings
                Button {
                    openSettings("com.apple.preference.security?Privacy_LocalNetwork")
                } label: { Label("Privacy settings", systemImage: "arrow.up.forward.square") }
            }
        }
    }
    private func check(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(Color.ember).frame(width: 20)
            Text(text).fixedSize(horizontal: false, vertical: true).lineSpacing(1)
        }
    }
    private var choices: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Which soundbar is yours?").font(.system(size: 16, weight: .semibold))
            ForEach(discovered.prefix(4), id: \.self) { ip in
                Button { verify(ip) } label: {
                    HStack {
                        Image(systemName: "hifispeaker").foregroundStyle(Color.ember)
                        Text("SB3851-D0")
                        Spacer()
                        Text(ip).monospacedDigit().foregroundStyle(Color.dim)
                        Image(systemName: "chevron.right")
                    }.padding(10).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
                }.buttonStyle(PressStyle())
            }
            if discovered.count > 4 {
                Menu("More soundbars") {
                    ForEach(discovered.dropFirst(4), id: \.self) { ip in Button(ip) { verify(ip) } }
                }
            }
        }
    }

    private var temporaryNetwork: some View {
        VStack(alignment: .leading, spacing: 13) {
            blurb("Join the bar’s temporary Wi-Fi", "Have your home Wi-Fi name and password ready. Keep vizi.OG open while you switch networks.")
            check("wifi", "Open Wi-Fi settings on this Mac. Join the network named for VIZIO or your soundbar.")
            check("dot.radiowaves.left.and.right", "No VIZIO network? On the soundbar remote, open Menu, find Link, select On and press Play. Check Wi-Fi again.")
            check("checkmark.circle", "Stay connected even if macOS says “No Internet”. Come back here and choose “I’ve joined the bar”.")
            wifiSettings.controlSize(.large)
            DisclosureGroup("Still can’t find the setup network?", isExpanded: $setupHelp) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Make sure the bar is on. If it has an Ethernet cable, unplug that cable for Wi-Fi setup.")
                    Text("A factory reset erases settings and pairings on the bar. Use it only as a last resort.")
                        .foregroundStyle(Color.ember)
                    Text("To reset an SB3851-D0, hold Bluetooth and Volume Down together on the bar for 5 seconds. Check Wi-Fi again after it restarts.")
                }.foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            }.onChange(of: setupHelp) { if setupHelp { manual = false } }
        }
    }
    private func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:" + pane) { NSWorkspace.shared.open(url) }
    }
    private var wifiSettings: some View {
        Button { openSettings("com.apple.wifi-settings-extension") } label: {
            Label("Wi-Fi settings", systemImage: "arrow.up.forward.square")
        }
    }

    private var addressForm: some View {
        DisclosureGroup("Enter IP address manually", isExpanded: $manual) {
            VStack(alignment: .leading, spacing: 7) {
                Text(setup && step == .locate
                     ? "On the bar’s network, look for Router in Wi-Fi Details → TCP/IP."
                     : "Find the soundbar’s address in your router’s list of connected devices.")
                    .foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
                HStack {
                    TextField("Soundbar IP address", text: $address)
                        .font(.system(size: 13, design: .monospaced))
                        .onChange(of: address) { problem = nil }
                    Button("Check address") { verify(trimmedAddress) }.disabled(trimmedAddress.isEmpty)
                        .keyboardShortcut(.defaultAction)
                }.controlSize(.large)
            }.padding(.top, 7)
        }.foregroundStyle(Color.dim)
            .onChange(of: manual) { if manual { setupHelp = false } }
    }

    @ViewBuilder private func pairing(_ device: Device) -> some View {
        HStack {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.mintLight)
            Text("Found SB3851-D0").fontWeight(.medium)
            Spacer()
            Text(device.ip).monospacedDigit().foregroundStyle(.secondary)
        }.padding(14).background(.white.opacity(0.045), in: .rect(cornerRadius: 10))
        if case .confirm = step {
            HStack(alignment: .center, spacing: 17) {
                Image(systemName: "plus.circle.fill").font(.system(size: 36)).foregroundStyle(Color.ember)
                blurb("Press Volume Up now", "When you hear the beep, press + once on the soundbar itself. Immediately confirm below.")
            }
            Text("Missed the beep? Go back and wait a minute before trying again.")
                .foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
        } else {
            if device.auth != nil {
                blurb("This Mac has a saved pairing", "Use it if the bar still knows this Mac. If the bar was reset or stopped accepting changes, choose Pair again.")
            } else {
                blurb("Pair this Mac", "Pairing lets this Mac control your soundbar. Stand close enough to reach the buttons on top of the bar.")
            }
            check("plus.circle", "When pairing starts, listen for the beep. Press Volume Up (+) on the bar itself, then quickly confirm here.")
            if device.auth == nil && model.device?.auth != nil {
                Text("Pairing this bar replaces the saved connection on this Mac. Your presets stay here.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func wifi(_ device: Device) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            blurb("Which Wi-Fi should the bar use?", "Keep your Mac on the setup network for now. Scan for your home Wi-Fi or type its name. vizi.OG won’t save the password.")
            Text("Home Wi-Fi name").fontWeight(.medium)
            HStack {
                TextField("Network name", text: $ssid)
                    .onChange(of: ssid) { password = ""; problem = nil }
                if !networks.isEmpty {
                    Menu("Networks") {
                        ForEach(networks, id: \.self) { item in Button(item) { ssid = item } }
                    }.fixedSize()
                }
                Button(scanned ? "Scan again" : "Scan") { scan(device) }
            }.controlSize(.large)
            if scanned && networks.isEmpty {
                Text("The bar found no Wi-Fi networks. Check that your router is on, then scan again or type the exact network name above.")
                    .foregroundStyle(Color.ember).fixedSize(horizontal: false, vertical: true)
            }
            Text("Home Wi-Fi password").fontWeight(.medium)
            SecureField("Password", text: $password).controlSize(.large)
        }
    }

    @ViewBuilder private var reconnect: some View {
        if searchState == .multiple {
            choices
        } else {
            blurb(searchState.missed ? "The bar hasn’t appeared yet" : "Switch this Mac back to “\(ssid)”",
                  searchState.missed
                  ? "Check that your Mac is on “\(ssid)”. Wait a few seconds and search again. If the bar’s setup network is still visible, rejoin it and choose Retry Wi-Fi setup to check the password."
                  : "Use Wi-Fi settings to join “\(ssid)”. Give the soundbar a moment, then choose Find my soundbar to verify the connection.")
            wifiSettings.controlSize(.large)
        }
    }

    @ViewBuilder private var actions: some View {
        switch step {
        case .locate where setup:
            primary("I’ve joined the bar") { checkRouter() }
        case .locate, .reconnect:
            if home && model.isOnline && searchState == .idle {
                Button("Find another bar") { find() }.buttonStyle(.plain).padding(.trailing, 6)
                primary("Done") { dismiss() }
            } else {
                primary(searchState == .idle ? "Find my soundbar" : "Search again") { find() }
            }
        case .verified:
            if let device = candidate {
                if device.auth != nil {
                    Button("Pair again") { startPair(device) }.controlSize(.large)
                    primary(setup ? "Use saved pairing" : "Connect") { connect(device) }
                } else {
                    primary("Start pairing") { startPair(device) }
                }
            }
        case let .confirm(token, challenge):
            primary("I pressed Volume Up") {
                guard let device = candidate else { return }
                finishPair(device, token, challenge)
            }
        case .network:
            primary("Join network…") { confirmJoin = true }.disabled(ssid.isEmpty)
        }
    }

    private func primary(_ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).fontWeight(.semibold).foregroundStyle(.black)
                .padding(.horizontal, 16).frame(height: 32)
                .background(Color.ember, in: .rect(cornerRadius: 9))
        }.buttonStyle(PressStyle(tint: .ember))
            .keyboardShortcut(manual && (step == .locate || step == .reconnect) ? nil : .defaultAction)
    }
    private var trimmedAddress: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func goBack() {
        problem = nil
        note = nil
        password = ""
        searchState = .idle
        switch step {
        case .network, .confirm:
            step = .verified
        case .verified:
            step = .locate
            candidate = nil
            networks = []
            scanned = false
            ssid = ""
        case .locate:
            reset()
        case .reconnect:
            step = .network
            note = "Make sure your Mac is back on the bar’s temporary Wi-Fi before trying again."
        }
    }

    private func reset() {
        step = .locate
        setup = false
        searchState = .idle
        address = model.device?.ip ?? ""
        discovered = []
        reportedAddress = nil
        manual = false
        setupHelp = false
        candidate = nil
        networks = []
        scanned = false
        ssid = ""
        password = ""
        note = nil
        problem = nil
    }

    private func run(_ status: String, cancellable: Bool = false, _ operation: @escaping @MainActor () async throws -> Void) {
        guard busy == nil else { return }
        busy = status
        problem = nil
        note = nil
        let job = Task {
            defer {
                if !Task.isCancelled { busy = nil; searchJob = nil }
            }
            do { try await operation() }
            catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
        }
        if cancellable { searchJob = job }
    }
    private func cancelSearch() {
        guard let job = searchJob else { return }
        job.cancel()
        searchJob = nil
        busy = nil
    }

    private func checkRouter() {
        run("Checking the bar’s Wi-Fi…", cancellable: true) {
            manual = false
            setupHelp = false
            let ip = await SoundbarDiscovery.wifiRouter()
            try Task.checkCancellation()
            guard let ip else {
                problem = "This Mac has no Wi-Fi router address yet. Join the soundbar’s Wi-Fi, wait a few seconds and try again."
                return
            }
            do { try await inspect(ip) }
            catch {
                if !Task.isCancelled {
                    problem = "We couldn’t verify the soundbar on this Wi-Fi. Make sure this Mac joined the bar’s temporary network. If it’s missing, open the help above."
                }
            }
        }
    }

    private func find() {
        run("Looking for your soundbar…", cancellable: true) {
            manual = false
            let result = await SoundbarDiscovery.search()
            try Task.checkCancellation()
            let returning = step == .reconnect
            let oldSetupIP = returning ? candidate?.ip : nil
            discovered = result.addresses.filter { $0 != oldSetupIP }
            if discovered.count > 1 {
                searchState = .multiple
                return
            }
            // A saved or newly reported address can still work on networks
            // that don't forward Bonjour. Manual input has its own explicit check.
            let fallback = returning ? reportedAddress : (model.isOnline ? nil : model.device?.ip)
            guard let ip = discovered.first ?? fallback, !ip.isEmpty, ip != oldSetupIP else {
                searchState = result.unavailable ? .unavailable : .empty
                return
            }
            do {
                try await inspect(ip)
            } catch let failure as DeviceError where failure.code == "offline" {
                try Task.checkCancellation()
                searchState = result.unavailable ? .unavailable : .unreachable
            }
        }
    }

    private func verify(_ ip: String) {
        run("Checking the soundbar…", cancellable: true) {
            try await inspect(ip)
        }
    }

    private func inspect(_ ip: String) async throws {
        try Task.checkCancellation()
        if step == .reconnect && ip == candidate?.ip {
            problem = "That’s the temporary setup address. Connect this Mac to your home Wi-Fi and search again."
            return
        }
        let expected = step == .reconnect ? candidate?.identifier : nil
        let response = try await Engine.call("probe", Device(ip: ip, identifier: expected))
        try Task.checkCancellation()
        guard let id = response["identifier"] as? String, !id.isEmpty else {
            problem = "The soundbar didn’t return its identity. Check the address and try again."
            return
        }
        if step == .reconnect {
            guard var bar = candidate, bar.identifier == id else {
                problem = "A different soundbar answered. Check the network and search again."
                return
            }
            // Verification now commits a saved connection. Don't dismiss mid-save.
            searchJob = nil
            bar.ip = ip
            try await model.connect(bar)
            model.show("Soundbar reconnected")
            dismiss()
        } else {
            let known = model.device
            let auth = known?.identifier == id ? known?.auth : nil
            if home {
                // Users sometimes launch while already on the temporary Wi-Fi.
                // Only infer setup after a verified SB3851 answers as the router.
                let router = await SoundbarDiscovery.wifiRouter()
                try Task.checkCancellation()
                if router == ip { setup = true }
            }
            candidate = Device(ip: ip, auth: auth, identifier: id)
            address = ip
            manual = false
            searchState = .idle
            step = .verified
        }
    }

    private func scan(_ device: Device) {
        run("Asking the soundbar to scan for Wi-Fi…") {
            scanned = false
            networks = []
            let reply = try await Engine.call("scan", device)
            networks = Array(Set(reply["networks"] as? [String] ?? [])).sorted()
            scanned = true
        }
    }
    private func startPair(_ device: Device) {
        run("Starting pairing…") {
            let reply = try await Engine.call("pairStart", device)
            guard let token = (reply["token"] as? NSNumber)?.int64Value,
                  let challenge = reply["challenge"] as? Int else {
                problem = "Pairing could not start. Wait a minute, then try again."
                return
            }
            step = .confirm(token, challenge)
        }
    }

    private func finishPair(_ device: Device, _ token: Int64, _ challenge: Int) {
        run("Confirming pairing…") {
            step = .verified // A challenge can only be submitted once.
            let reply = try await Engine.call("pairConfirm", device, extra: ["token": token, "challenge": challenge])
            guard let auth = reply["auth"] as? String, !auth.isEmpty else {
                problem = "Pairing was not confirmed. Try again in a minute."
                return
            }
            var paired = device
            paired.auth = auth
            candidate = paired
            try await use(paired)
        }
    }

    private func connect(_ device: Device) {
        run("Connecting…") { try await use(device) }
    }

    private func use(_ device: Device) async throws {
        do {
            try await model.connect(device)
        } catch let failure as DeviceError where setup && failure.code == "device" {
            // The setup network can expose Wi-Fi menus before the audio
            // menus are ready. Retain the pinned pairing in this sheet.
            note = "Audio settings are unavailable. Keep this window open until you reconnect to save the pairing."
        }
        if setup { step = .network } else { model.show("Soundbar connected"); dismiss() }
    }

    private func join(_ device: Device) {
        run("Joining Wi-Fi. This may take a minute…") {
            let credentials: [String: Any] = ["ssid": ssid, "password": password]
            password = ""
            let reply = try await Engine.call("join", device, extra: credentials)
            reportedAddress = reply["address"] as? String
            address = reportedAddress ?? ""
            searchState = .idle
            manual = false
            discovered = []
            step = .reconnect
            if reply["pending"] as? Bool != false {
                note = "The bar hasn’t confirmed the connection yet. We’ll check it on your home Wi-Fi."
            }
        }
    }
}
