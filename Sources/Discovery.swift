import Foundation
import SystemConfiguration

/// Only listen for advertised Vizio services. Each address still needs the
/// SmartCast identity check before it can be trusted with saved credentials.
@MainActor
final class SoundbarDiscovery: NSObject, @preconcurrency NetServiceBrowserDelegate, @preconcurrency NetServiceDelegate {
    private let browser = NetServiceBrowser()
    private var services: [NetService] = []
    private var found = Set<String>()

    private var failed = false

    static func addresses() async -> [String] { await search().addresses }

    static func search() async -> (addresses: [String], unavailable: Bool) {
        let search = SoundbarDiscovery()
        search.browser.delegate = search
        search.browser.searchForServices(ofType: "_viziocast._tcp.", inDomain: "local.")
        // Keep the run loop available for Bonjour callbacks and Mac Wi-Fi changes.
        try? await Task.sleep(for: .seconds(3))
        search.browser.stop()
        search.services.forEach { $0.stop() }
        return (Task.isCancelled ? [] : search.found.sorted(), search.failed)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        failed = true
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        guard service.name.localizedCaseInsensitiveContains("SB3851") else { return }
        services.append(service)
        service.delegate = self
        service.resolve(withTimeout: 2.5)
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard sender.port == 9000 else { return }
        for data in sender.addresses ?? [] where data.count >= MemoryLayout<sockaddr_in>.size {
            let socket = data.withUnsafeBytes { $0.loadUnaligned(as: sockaddr_in.self) }
            guard socket.sin_family == AF_INET else { continue }
            var address = socket.sin_addr
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            if inet_ntop(AF_INET, &address, &buffer, socklen_t(buffer.count)) != nil {
                found.insert(String(cString: buffer))
            }
        }
    }

    /// The temporary Wi-Fi may have no internet route. Read its own DHCP
    /// gateway instead of the default route, which might point to Ethernet.
    nonisolated static func wifiRouter() async -> String? {
        await Task.detached(priority: .userInitiated) {
            guard let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] else { return nil }
            for interface in interfaces {
                guard SCNetworkInterfaceGetInterfaceType(interface) == kSCNetworkInterfaceTypeIEEE80211,
                      let name = SCNetworkInterfaceGetBSDName(interface) as String? else { continue }
                let task = Process()
                let pipe = Pipe()
                task.executableURL = URL(fileURLWithPath: "/usr/sbin/ipconfig")
                task.arguments = ["getoption", name, "router"]
                task.standardOutput = pipe
                task.standardError = FileHandle.nullDevice
                do { try task.run() } catch { continue }
                let output = pipe.fileHandleForReading.readDataToEndOfFile()
                task.waitUntilExit()
                let ip = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                if task.terminationStatus == 0 && !ip.isEmpty { return ip }
            }
            return nil
        }.value
    }
}
