import Foundation
import Security

/// Safe to resume when iOS evicts the app during a trip to Wi-Fi Settings.
/// Never store the Wi-Fi name or password or automatically repeat a join.
struct PendingSetup: Codable, Equatable {
    let device: Device
    let waitingForHome: Bool
    let reportedAddress: String?
}

/// Presets are ordinary application data. Only the Keychain holds the pairing.
struct Library {
    let folder: URL
    private let service: String
    private let account: String

    init(folder: URL? = nil, account: String = "soundbar") {
        self.folder = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.service = (Bundle.main.bundleIdentifier ?? "com.wwwizarddd.viziog") + ".pairing"
        self.account = account
    }

    private func lookup(_ suffix: String) -> [String:Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account + suffix,
         kSecAttrSynchronizable as String: false]
    }
    private func read<T: Decodable>(_ type: T.Type, suffix: String) throws -> T? {
        var request = lookup(suffix)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw DeviceError("Unlock your iPhone to load the pairing.")
        }
        return try JSONDecoder().decode(type, from: data)
    }

    func loadDevice() throws -> Device? {
        guard let item = try read(Device.self, suffix: "") else { return nil }
        guard item.identifier?.isEmpty == false, item.auth?.isEmpty == false else {
            throw DeviceError("This pairing is incomplete. Pair again in Connection.")
        }
        return item
    }

    func saveDevice(_ device: Device) throws {
        guard device.identifier?.isEmpty == false, device.auth?.isEmpty == false else {
            throw DeviceError("Finish pairing before saving this soundbar.")
        }
        try write(device, suffix: "")
    }

    func loadSetup() throws -> PendingSetup? {
        try read(PendingSetup.self, suffix: ".setup")
    }

    func saveSetup(_ setup: PendingSetup) throws {
        try write(setup, suffix: ".setup")
    }

    private func write<T: Encodable>(_ device: T, suffix: String) throws {
        let lookup = lookup(suffix)
        let update: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(device),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        var status = SecItemUpdate(lookup as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(lookup.merging(update) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw DeviceError("Couldn’t save the pairing in Keychain. Unlock this iPhone and try again.")
        }
    }

    func deleteDevice() throws { try delete(suffix: "") }
    func deleteSetup() throws { try delete(suffix: ".setup") }
    private func delete(suffix: String) throws {
        let status = SecItemDelete(lookup(suffix) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw DeviceError("Couldn’t remove the saved pairing. Unlock this iPhone and try again.")
        }
    }

    private var presets: URL { folder.appendingPathComponent("Presets.json") }
    func loadPresets() throws -> [Preset] {
        guard FileManager.default.fileExists(atPath: presets.path) else { return [] }
        return try JSONDecoder().decode([Preset].self, from: Data(contentsOf: presets))
    }
    func savePresets(_ values: [Preset]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(values).write(to: presets, options: [.atomic, .completeFileProtection])
    }
}
