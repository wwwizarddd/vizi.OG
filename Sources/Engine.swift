import Foundation

struct Device: Codable, Equatable, Sendable {
    var ip: String
    var auth: String? = nil
    var identifier: String? = nil
}

struct DeviceError: LocalizedError {
    let message: String
    var code: String = "local"
    var errorDescription: String? { message }
    init(_ message: String, code: String = "local") { self.message = message; self.code = code }
}

struct Snapshot {
    let mix: Mix
    let inputs: [String]
    let identifier: String

    init(_ response: [String: Any]) throws {
        guard let values = response["values"] as? [String: Any],
              let names = response["inputs"] as? [String],
              let key = response["identifier"] as? String, !key.isEmpty else {
            throw DeviceError("The soundbar returned an incomplete response.")
        }
        let audio = try JSONDecoder().decode([String:AudioValue].self, from: JSONSerialization.data(withJSONObject: values))
        mix = Mix.valid(audio)
        guard mix.count == Setting.allCases.count else {
            let missing = Setting.allCases.filter { !Mix.valid(audio).keys.contains($0) }.map(\.label).joined(separator: ", ")
            throw DeviceError("Unexpected values from the bar for " + missing + ".")
        }
        inputs = names
        identifier = key
    }
}

enum Engine {
    static func call(_ op: String, _ device: Device, extra: [String: Any] = [:]) async throws -> [String: Any] {
        var payload = extra
        payload["op"] = op
        payload["ip"] = device.ip
        payload["identifier"] = device.identifier
        payload["auth"] = device.auth
        let data = try JSONSerialization.data(withJSONObject: payload)
        guard let helper = Bundle.main.url(forAuxiliaryExecutable: "smartcast") else {
            throw DeviceError("The SmartCast helper is missing. Rebuild vizi.OG.")
        }
        let result: Data = try await withCheckedThrowingContinuation { reply in
            DispatchQueue.global(qos: .userInitiated).async {
                let task = Process(), stdin = Pipe(), stdout = Pipe()
                task.executableURL = helper
                task.standardInput = stdin
                task.standardOutput = stdout
                task.standardError = FileHandle.nullDevice
                do {
                    try task.run()
                    try stdin.fileHandleForWriting.write(contentsOf: data)
                    try stdin.fileHandleForWriting.close()
                    let data = try stdout.fileHandleForReading.readToEnd()
                    task.waitUntilExit()
                    reply.resume(returning: data ?? Data())
                } catch {
                    if task.isRunning { task.terminate() }
                    reply.resume(throwing: DeviceError("The SmartCast helper could not run."))
                }
            }
        }
        guard let json = try? JSONSerialization.jsonObject(with: result) as? [String: Any] else {
            throw DeviceError("The SmartCast helper stopped unexpectedly.")
        }
        guard json["ok"] as? Bool == true else {
            throw DeviceError(json["error"] as? String ?? "Couldn’t contact the soundbar.", code: json["code"] as? String ?? "device")
        }
        return json
    }
}

// The standalone app has its own library. Only an explicit import reads old profiles.
struct Library {
    let folder: URL
    let legacy: URL

    init(folder: URL? = nil, legacy: URL? = nil) {
        let fm = FileManager.default
        self.folder = folder ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!.appendingPathComponent("local.vizioclassic.mac")
        self.legacy = legacy ?? fm.homeDirectoryForCurrentUser.appendingPathComponent(".vizio-control")
    }

    private func save<T: Encodable>(_ item: T, file: String) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let url = folder.appendingPathComponent(file)
        try JSONEncoder().encode(item).write(to: url, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
    func savePresets(_ presets: [Preset]) throws { try save(presets, file: "Presets.json") }
    func saveDevice(_ device: Device) throws { try save(device, file: "Device.json") }
    func loadDevice() throws -> Device? {
        let local = folder.appendingPathComponent("Device.json")
        guard FileManager.default.fileExists(atPath: local.path) else { return nil }
        return try JSONDecoder().decode(Device.self, from: Data(contentsOf: local))
    }
    func loadPresets() throws -> [Preset] {
        let url = folder.appendingPathComponent("Presets.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([Preset].self, from: Data(contentsOf: url))
    }
    func legacyProfiles() throws -> [Preset] {
        struct Profile: Decodable { var name: String; var values: [String: AudioValue] }
        let path = legacy.appendingPathComponent("profiles")
        guard FileManager.default.fileExists(atPath: path.path) else { return [] }
        let files = try FileManager.default.contentsOfDirectory(at: path, includingPropertiesForKeys: nil)
        let list: [Preset] = files.filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }.compactMap { url in
            guard let profile = try? JSONDecoder().decode(Profile.self, from: Data(contentsOf: url)) else { return nil }
            let mix = Mix.valid(profile.values)
            guard !Setting.presetKeys.isDisjoint(with: mix.keys) else { return nil }
            return .custom(profile.name, mix: mix, includeVolume: true)
        }
        return list
    }
}
