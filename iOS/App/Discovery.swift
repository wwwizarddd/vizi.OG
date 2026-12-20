import Darwin
import Foundation
import Network

/// Only collect candidates here. A Bonjour name or a Wi-Fi gateway is never
/// proof that a device should receive a pairing token or network credentials.
@MainActor
final class SoundbarDiscovery: NSObject, @preconcurrency NetServiceBrowserDelegate, @preconcurrency NetServiceDelegate {
    private let browser = NetServiceBrowser()
    private var services: [NetService] = []
    private var found = Set<String>()
    private var failed = false

    static func addresses() async -> [String] { await search().addresses }

    static func search() async -> (addresses: [String], unavailable: Bool) {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test") {
            return ([], ProcessInfo.processInfo.arguments.contains("--discovery-unavailable"))
        }
        #endif
        let search = SoundbarDiscovery()
        search.browser.delegate = search
        search.browser.searchForServices(ofType: "_viziocast._tcp.", inDomain: "local.")
        try? await Task.sleep(for: .seconds(4))
        search.browser.delegate = nil
        search.browser.stop()
        for service in search.services {
            service.delegate = nil
            service.stop()
        }
        return (Task.isCancelled ? [] : search.found.sorted(), search.failed)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        failed = true
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        // The instance name is user-editable. Verify the model and pin in
        // the engine, after selecting a local service on the bar's port.
        services.append(service)
        service.delegate = self
        service.resolve(withTimeout: 3)
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard sender.port == 9000 else { return }
        for data in sender.addresses ?? [] where data.count >= MemoryLayout<sockaddr_in>.size {
            let socket = data.withUnsafeBytes { $0.loadUnaligned(as: sockaddr_in.self) }
            guard socket.sin_family == AF_INET else { continue }
            var address = socket.sin_addr
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &address, &buffer, socklen_t(buffer.count)) != nil else { continue }
            let ip = String(cString: buffer)
            if Self.isLocalIPv4(ip) { found.insert(ip) }
        }
    }

    /// The bar's setup Wi-Fi can be active while cellular carries the
    /// internet connection. Never choose a gateway from the default path.
    static func wifiRouter() async -> String? {
        let monitor = NWPathMonitor(requiredInterfaceType: .wifi)
        let (updates, source) = AsyncStream<NWPath>.makeStream()
        monitor.pathUpdateHandler = { path in
            source.yield(path)
            source.finish()
        }
        monitor.start(queue: .main)
        defer { monitor.cancel() }
        for await path in updates {
            for case let .hostPort(.ipv4(address), _) in path.gateways {
                let ip = address.rawValue.map { String($0) }.joined(separator: ".")
                if isLocalIPv4(ip) { return ip }
            }
        }
        return nil
    }

    /// Match the engine's private and link-local IPv4 policy.
    nonisolated static func isLocalIPv4(_ ip: String) -> Bool {
        guard !ip.utf8.contains(0), let address = IPv4Address(ip) else { return false }
        let bytes = address.rawValue
        return bytes[0] == 10
            || (bytes[0] == 172 && (16...31).contains(bytes[1]))
            || (bytes[0] == 192 && bytes[1] == 168)
            || (bytes[0] == 169 && bytes[1] == 254)
    }
}
