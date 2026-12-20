import SwiftUI
import UIKit

/// Discovery can only suggest a device. Pairing and Wi-Fi changes always
/// require an explicit action after checking the soundbar's identity.
@MainActor
struct ConnectionSheet: View {
    @EnvironmentObject private var model: Controller
    @Environment(\.dismiss) private var dismiss

    private enum Step: Hashable {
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

    private enum Field { case address, ssid, password }
    @FocusState private var focus: Field?
    @State private var confirmForget = false
    @State private var confirmDiscard = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if setup {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Step \(stage) of 4").font(.subheadline.bold()).foregroundStyle(Color.ember)
                            ProgressView(value: Double(stage), total: 4).accessibilityHidden(true)
                        }
                    }
                    if let note { hint("info.circle", note) }
                    switch step {
                    case .locate where setup: temporaryNetwork
                    case .locate where model.pendingSetup != nil: pausedSetup
                    case .locate: homeChoices
                    case .verified:
                        if let candidate { pairing(candidate) }
                    case let .confirm(token, challenge):
                        if let candidate { volumeUp(candidate, token, challenge) }
                    case .network:
                        if let candidate { wifi(candidate) }
                    case .reconnect: reconnect
                    }
                }
                .padding(20)
                .disabled(busy != nil)
            }
            .id(step)
            .id(setup)
            .scrollDismissesKeyboard(.interactively)
            .background(Color.canvas.ignoresSafeArea())
            .navigationTitle(setup ? "Wi-Fi setup" : "Connection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !home {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Back", systemImage: "chevron.left") { goBack() }
                            .disabled(busy != nil)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close", systemImage: "xmark") {
                        cancelSearch()
                        dismiss()
                    }.disabled(!canCancel)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focus = nil }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let busy {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text(busy).font(.subheadline.weight(.medium))
                        Spacer()
                        if searchJob != nil {
                            Button("Stop") { cancelSearch() }.frame(minHeight: 44)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(.regularMaterial)
                }
            }
        }
        .fontDesign(.rounded)
        .preferredColorScheme(.dark)
        .tint(Color.ember)
        .interactiveDismissDisabled(!canCancel)
        .onAppear {
            reset()
            if model.unreachable && !model.isDemo { searchState = .unreachable }
        }
        .onDisappear { cancelSearch(); password = "" }
        .alert("Join “\(ssid)”?", isPresented: $confirmJoin) {
            Button("Cancel", role: .cancel) { }
            Button("Join network") { if let candidate { join(candidate) } }
        } message: {
            Text(password.isEmpty
                 ? "You left the password blank. Continue only if this network is open. Next you’ll switch this iPhone back to “\(ssid)”."
                 : "Your paired soundbar will receive the Wi-Fi name and password. Its setup network may disappear. Next you’ll switch this iPhone back to “\(ssid)”.")
        }
        .alert("Forget this soundbar?", isPresented: $confirmForget) {
            Button("Cancel", role: .cancel) { }
            Button("Forget", role: .destructive) {
                do {
                    try model.forgetDevice()
                    dismiss()
                } catch { problem = error.localizedDescription }
            }
        } message: {
            Text("This removes the saved pairing from this iPhone. Your presets and the soundbar’s Wi-Fi settings stay in place.")
        }
        .alert("Discard Wi-Fi setup?", isPresented: $confirmDiscard) {
            Button("Keep setup", role: .cancel) { }
            Button("Discard setup", role: .destructive) {
                do {
                    try model.discardSetup()
                    reset()
                } catch { problem = error.localizedDescription }
            }
        } message: {
            Text("This clears the unfinished setup from this iPhone. Your presets, saved connection and the bar’s Wi-Fi settings stay in place. You may need to pair again.")
        }
        .alert("Connection issue", isPresented: Binding(
            get: { problem != nil }, set: { if !$0 { problem = nil } }
        )) {
            Button("OK", role: .cancel) { problem = nil }
        } message: { Text(problem ?? "") }
    }

    @ViewBuilder private var pausedSetup: some View {
        if let pending = model.pendingSetup {
            intro("Finish Wi-Fi setup", pending.waitingForHome
                  ? "You paired your SB3851-D0. Resume to check whether the bar joined your home Wi-Fi."
                  : "You paired your SB3851-D0. Resume to choose its home Wi-Fi network.")
            VStack(alignment: .leading, spacing: 14) {
                hint("lock.fill", "This iPhone saved the pairing for setup. Your Wi-Fi name and password weren’t saved.")
                if let current = model.device, current.identifier != pending.device.identifier {
                    detail("You can still use your saved soundbar. This iPhone will switch to the new bar once it’s verified on home Wi-Fi.")
                }
            }.connectionPanel()
            action("Resume setup", icon: "arrow.right", perform: resumeSetup)
                .accessibilityIdentifier("connection.resume")
            if model.device != nil {
                action("Use saved soundbar", icon: "hifispeaker", primary: false) {
                    if model.isDemo { model.leaveDemo() }
                    dismiss()
                }
                .accessibilityIdentifier("connection.useSaved")
            } else {
                action("Continue later", icon: "clock", primary: false) { dismiss() }
            }
            Divider()
            Button(role: .destructive) { confirmDiscard = true } label: {
                Text("Discard setup").frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("connection.discard")
        }
    }

    @ViewBuilder private var homeChoices: some View {
        if searchState == .multiple {
            choices
        } else if searchState.missed {
            intro(searchState == .unavailable ? "Search unavailable" : "No soundbar found",
                  model.device?.auth != nil
                  ? "Your pairing is still saved. Check these before you pair again."
                  : "If you changed routers or your bar needs Wi-Fi, choose Set up Wi-Fi below.")
            VStack(alignment: .leading, spacing: 14) {
                hint("power", "Turn on the bar and give it a moment to start.")
                hint("wifi", "Use the same home network for both devices. Guest Wi-Fi can block discovery.")
                localNetworkHelp
            }.connectionPanel()
        } else if model.isOnline, let device = model.device {
            intro("Soundbar connected", "This iPhone is paired and ready to control your bar.")
            deviceBadge(device)
            Button { verify(device.ip) } label: {
                Text("Check pairing").frame(minHeight: 44)
            }
        } else {
            intro("Already on Wi-Fi?", "Turn on your soundbar and join the same home Wi-Fi on this iPhone. If asked, allow Local Network access so vizi.OG can find the bar.")
        }
        action(searchState != .idle ? "Search again" : model.isOnline ? "Find another bar" : "Find my soundbar",
               icon: "magnifyingglass", perform: find)
            .accessibilityIdentifier("connection.find")

        VStack(alignment: .leading, spacing: 14) {
            Text("New router or first setup?").font(.title3.bold())
            detail("Use the bar’s temporary network to connect it to your home Wi-Fi.")
            action("Set up Wi-Fi", icon: "wifi", primary: false) {
                reset()
                address = ""
                setup = true
            }
            .accessibilityIdentifier("connection.setup")
        }.connectionPanel()

        manualAddress
        Divider()
        Button {
            dismiss()
            if model.isDemo { model.leaveDemo() } else { model.enterDemo() }
        } label: {
            Label(model.isDemo ? "Leave preview" : "Preview offline", systemImage: "play.circle")
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .accessibilityIdentifier("connection.preview")
        .accessibilityHint("Explore the controls without sending commands to your soundbar.")
        if model.device?.auth != nil {
            Button(role: .destructive) { confirmForget = true } label: {
                Text("Forget soundbar").frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("connection.forget")
        }
        AboutButton()
    }

    private var localNetworkHelp: some View {
        VStack(alignment: .leading, spacing: 4) {
            hint("lock.shield", "In Settings → Privacy & Security → Local Network, allow access for vizi.OG.")
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Label("Open app settings", systemImage: "arrow.up.forward.app").frame(minHeight: 44)
            }
        }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 10) {
            intro("Which soundbar?", "Select an address to verify the device.")
            ForEach(discovered, id: \.self) { ip in
                Button { verify(ip) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "hifispeaker")
                        Text(ip).monospacedDigit()
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.bold())
                    }
                    .frame(minHeight: 44)
                    .connectionPanel()
                }
            }
        }
    }

    @ViewBuilder private var temporaryNetwork: some View {
        intro("Join the bar’s Wi-Fi", "Have your home Wi-Fi name and password handy. You’ll use them in step 3.")
        VStack(alignment: .leading, spacing: 16) {
            hint("1.circle.fill", "On this iPhone, open Settings → Wi-Fi. Join the network named for VIZIO or your soundbar.")
            hint("2.circle.fill", "No VIZIO network? On the bar’s remote, open Menu, find Link, select On and press Play. Check Wi-Fi again.")
            hint("3.circle.fill", "Stay connected even if you see “No Internet Connection”. Return here and allow Local Network access if asked.")
        }.connectionPanel()
        action("I’ve joined the bar", icon: "checkmark", perform: checkRouter)
        manualAddress
        DisclosureGroup(isExpanded: $setupHelp) {
            VStack(alignment: .leading, spacing: 12) {
                detail("Turn on the bar and unplug any Ethernet cable during setup. Try Link again and give the network a minute to appear.")
                localNetworkHelp
                hint("exclamationmark.triangle", "A factory reset erases settings and pairings on the bar. Use it only as a last resort.")
                detail("On the SB3851-D0, hold Bluetooth and Volume Down together on the bar for 5 seconds. Check Wi-Fi again after it restarts.")
            }.padding(.top, 6)
        } label: {
            Text("Still can’t find the network?").font(.headline).frame(minHeight: 44)
        }
    }

    private var manualAddress: some View {
        let router = setup && step == .locate
        return DisclosureGroup(isExpanded: $manual) {
            VStack(alignment: .leading, spacing: 12) {
                detail(router
                       ? "In Settings → Wi-Fi, tap the info button beside the connected VIZIO network. Under IPv4 Address, copy the number beside Router."
                       : "Find the soundbar in your home router’s list of connected devices. Enter the bar’s IPv4 address here.")
                TextField(router ? "Router address" : "Soundbar IP address", text: $address)
                    .keyboardType(.numbersAndPunctuation)
                    .focused($focus, equals: .address)
                    .connectionField()
                    .accessibilityIdentifier("connection.address")
                action("Check address", icon: "arrow.right", primary: false) { verify(trimmedAddress) }
                    .disabled(trimmedAddress.isEmpty)
            }.padding(.top, 6)
        } label: {
            Text(router ? "Enter router address" : "Enter an IP address")
                .font(.headline).frame(minHeight: 44)
        }
    }

    @ViewBuilder private func pairing(_ device: Device) -> some View {
        if device.auth != nil {
            intro("Pairing found", "Try your saved pairing first. If you reset the soundbar or it no longer accepts changes, pair again.")
        } else {
            intro("Pair this iPhone", "Stand close enough to reach the buttons on top of the bar before you start.")
        }
        deviceBadge(device)
        hint("plus.circle.fill", "When pairing starts, listen for the beep. Press Volume Up (+) once on the bar itself, then quickly confirm here.")
        if device.auth != nil {
            action(setup ? "Use saved pairing" : "Connect", icon: "link") { connect(device) }
            action("Pair again", icon: "plus", primary: false) { startPair(device) }
        } else {
            if model.device?.auth != nil {
                detail(setup
                       ? "This iPhone will switch to this bar once it’s verified on home Wi-Fi. Your presets stay here."
                       : "Pairing this bar replaces the saved connection on this iPhone. Your presets stay here.")
            }
            action("Start pairing", icon: "link") { startPair(device) }
        }
    }

    @ViewBuilder private func volumeUp(_ device: Device, _ token: Int64, _ challenge: Int) -> some View {
        Image(systemName: "plus.circle.fill")
            .font(.system(size: 76)).foregroundStyle(Color.ember).accessibilityHidden(true)
        intro("Press Volume Up now", "When you hear the beep, press + once on the soundbar itself. Confirm below right away.")
        action("I pressed Volume Up", icon: "checkmark") { finishPair(device, token, challenge) }
        detail("Missed the beep? Go back and wait a minute before trying again.")
    }

    @ViewBuilder private func wifi(_ device: Device) -> some View {
        intro("Choose home Wi-Fi", "Keep your iPhone on the bar’s network for now. Ask the bar to find nearby networks or type your home Wi-Fi name.")
        action(scanned ? "Scan again" : "Scan for Wi-Fi", icon: "wifi", primary: false) { scan(device) }
        if scanned && networks.isEmpty {
            detail("The bar found no networks. Check that the router is on, scan again or enter the exact name below.")
        } else if !networks.isEmpty {
            Menu {
                ForEach(networks, id: \.self) { name in
                    Button(name) { ssid = name; focus = .password }
                }
            } label: {
                Label("Choose a network", systemImage: "chevron.up.chevron.down")
                    .frame(minHeight: 44)
            }
        }
        VStack(alignment: .leading, spacing: 10) {
            Text("Home Wi-Fi name").font(.headline)
            TextField("Network name", text: $ssid)
                .focused($focus, equals: .ssid)
                .submitLabel(.next)
                .onSubmit { focus = .password }
                .onChange(of: ssid) { password = "" }
                .connectionField()
            Text("Wi-Fi password").font(.headline).padding(.top, 6)
            SecureField("Password", text: $password)
                .focused($focus, equals: .password)
                .submitLabel(.done)
                .privacySensitive()
                .connectionField()
        }
        hint("lock.fill", "vizi.OG sends the password directly to your paired soundbar and doesn’t save it.")
        action("Join network", icon: "arrow.right") { focus = nil; confirmJoin = true }
            .disabled(ssid.isEmpty)
        pauseSetup
    }

    private var pauseSetup: some View {
        Button { reset() } label: {
            Text("Pause or discard setup").frame(maxWidth: .infinity, minHeight: 44)
        }
        .accessibilityIdentifier("connection.pause")
    }

    @ViewBuilder private var reconnect: some View {
        let network = ssid.isEmpty ? "your home Wi-Fi" : "“\(ssid)”"
        if searchState == .multiple {
            choices
        } else if searchState.missed {
            intro("Waiting for the bar", "Make sure this iPhone is back on \(network). Give the bar a moment to connect and search again.")
            localNetworkHelp
        } else {
            intro("Switch back to home Wi-Fi", "Open Settings → Wi-Fi and join \(network) on this iPhone. Return here to check the soundbar’s connection.")
        }
        action(searchState == .idle ? "Find my soundbar" : "Search again", icon: "magnifyingglass", perform: find)
            .accessibilityIdentifier("connection.find")
        manualAddress
        Divider()
        detail("If the bar’s temporary network is still visible, rejoin it to check the Wi-Fi name and password.")
        action("Retry Wi-Fi setup", icon: "arrow.counterclockwise", primary: false, perform: retrySetup)
        pauseSetup
    }

    private func deviceBadge(_ device: Device) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Color.mintLight)
            VStack(alignment: .leading, spacing: 4) {
                Text("VIZIO SB3851-D0").font(.headline)
                Text(device.ip).font(.subheadline.monospacedDigit()).foregroundStyle(Color.dim)
            }
            Spacer()
        }.connectionPanel()
    }

    private func intro(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
            detail(body)
        }
    }

    private func detail(_ text: String) -> some View {
        Text(text).foregroundStyle(Color.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
    }

    private func hint(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon).foregroundStyle(Color.ember).frame(width: 22).accessibilityHidden(true)
            Text(text).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func action(_ title: String, icon: String, primary: Bool = true, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: icon)
                .font(.headline)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 52)
        }.buttonStyle(ConnectionButtonStyle(primary: primary))
    }

    private var trimmedAddress: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Resume only the local UI. Checking a device and submitting a Wi-Fi
    /// change always require a new tap, even if iOS interrupted a join.
    private func resumeSetup() {
        guard let pending = model.pendingSetup else { return }
        reset()
        setup = true
        candidate = pending.device
        if pending.waitingForHome {
            reportedAddress = pending.reportedAddress
            address = reportedAddress ?? ""
            step = .reconnect
        } else {
            address = pending.device.ip
            step = .network
            note = "First, open Settings → Wi-Fi and rejoin the bar’s temporary VIZIO network."
        }
    }

    private func retrySetup() {
        guard let candidate else { return }
        do {
            try model.stageSetup(candidate)
            reportedAddress = nil
            address = candidate.ip
            manual = false
            discovered = []
            searchState = .idle
            password = ""
            step = .network
            note = "Make sure your iPhone is back on the bar’s temporary Wi-Fi before trying again."
        } catch { problem = error.localizedDescription }
    }

    private func goBack() {
        focus = nil
        problem = nil
        note = nil
        password = ""
        searchState = .idle
        switch step {
        case .network, .confirm:
            step = .verified
        case .verified:
            if setup && model.pendingSetup != nil { reset(); return }
            step = .locate
            candidate = nil
            networks = []
            scanned = false
            ssid = ""
        case .locate, .reconnect:
            reset()
        }
    }

    private func reset() {
        focus = nil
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
        focus = nil
        problem = nil
        note = nil
        let job = Task {
            defer {
                if !Task.isCancelled { busy = nil; searchJob = nil }
            }
            do {
                try Task.checkCancellation()
                try await operation()
            }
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
                manual = true
                problem = "iOS didn’t report the router address. Join the soundbar’s Wi-Fi, then enter the Router number from Settings below."
                return
            }
            do { try await inspect(ip) }
            catch {
                if !Task.isCancelled {
                    manual = true
                    problem = "We couldn’t verify the soundbar on this Wi-Fi. Check that this iPhone is on the VIZIO network and vizi.OG has Local Network access. You can also enter the setup router address below."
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
        guard SoundbarDiscovery.isLocalIPv4(ip) else {
            problem = "Enter a local IPv4 address, such as 192.168.1.24."
            return
        }
        if step == .reconnect && ip == candidate?.ip {
            problem = "That’s the temporary setup address. Connect this iPhone to your home Wi-Fi and search again."
            return
        }
        // A bar that omitted its serial during setup may report one later.
        // Check an existing certificate-only pin before asking for a new ID.
        let saved = model.device?.identifier
        let pin = saved?.hasPrefix("tls-") == true ? saved : nil
        let expected = step == .reconnect ? candidate?.identifier : pin
        let response: [String: Any]
        do {
            response = try await Engine.call("probe", Device(ip: ip, identifier: expected))
        } catch let error as DeviceError where step != .reconnect && pin != nil && error.code == "identity" {
            try Task.checkCancellation()
            response = try await Engine.call("probe", Device(ip: ip))
        }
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
            if model.pendingSetup == nil { model.show("Soundbar reconnected") }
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
            let reply: [String: Any]
            do {
                reply = try await Engine.call("scan", device)
            } catch let failure as DeviceError where failure.code == "auth" {
                password = ""
                step = .verified
                throw failure
            }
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
        if setup {
            // The bar can offer Wi-Fi configuration before its audio menus
            // become available. Don't adopt its temporary IP as a live remote.
            try model.stageSetup(device)
            step = .network
            return
        }
        try await model.connect(device)
        model.show("Soundbar connected")
        dismiss()
    }

    private func join(_ device: Device) {
        guard setup, step == .network, device == candidate,
              device == model.pendingSetup?.device,
              device.auth?.isEmpty == false, device.identifier?.isEmpty == false else {
            password = ""
            problem = "Verify and pair your soundbar before joining Wi-Fi."
            return
        }
        run("Joining Wi-Fi. This may take a minute…") {
            let credentials: [String: Any] = ["ssid": ssid, "password": password]
            password = ""
            // Record the recovery step before the first write. If iOS stops
            // this app mid-request, ask the user to check home Wi-Fi first.
            try model.stageSetup(device, waitingForHome: true)
            let reply: [String: Any]
            do {
                reply = try await Engine.call("join", device, extra: credentials)
            } catch {
                // The engine reports loss of contact after sending a password
                // as a pending join. A rejected request can be tried again.
                try model.stageSetup(device)
                if (error as? DeviceError)?.code == "auth" { step = .verified }
                throw error
            }
            reportedAddress = reply["address"] as? String
            address = reportedAddress ?? ""
            searchState = .idle
            manual = false
            discovered = []
            step = .reconnect
            if let reportedAddress {
                try model.stageSetup(device, waitingForHome: true, reportedAddress: reportedAddress)
            }
            if reply["pending"] as? Bool != false {
                note = "The bar hasn’t confirmed the connection yet. We’ll check it on your home Wi-Fi."
            }
        }
    }
}

private extension View {
    func connectionPanel() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.panel, in: .rect(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.rule))
    }

    func connectionField() -> some View {
        textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 52)
            .background(Color.panel, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.rule))
    }
}

private struct ConnectionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(primary ? Color.black : Color.ember)
            .background(primary ? Color.ember : Color.ember.opacity(0.11), in: .rect(cornerRadius: 16))
            .contentShape(.rect(cornerRadius: 16))
            .opacity(enabled ? (configuration.isPressed ? 0.72 : 1) : 0.45)
    }
}
