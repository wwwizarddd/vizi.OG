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

@MainActor
enum Engine {
    // Only the two pairing calls need a client ID. Use a random local ID,
    // independent of the Mac, and keep it out of device backups.
    private static func pairingID() throws -> String {
        do {
            let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                        appropriateFor: nil, create: true)
            var file = directory.appendingPathComponent("SmartCastClientID")
            if FileManager.default.fileExists(atPath: file.path) {
                return try String(contentsOf: file, encoding: .utf8)
            }
            let random = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            let id = "vizi-" + random.prefix(16)
            try Data(id.utf8).write(to: file, options: [.atomic, .completeFileProtection])
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try file.setResourceValues(flags)
            return String(id)
        } catch {
            throw DeviceError("Couldn’t open this iPhone’s pairing identity. Unlock the phone and try again.")
        }
    }

    static func call(_ op: String, _ device: Device, extra: [String: Any] = [:]) async throws -> [String: Any] {
        try Task.checkCancellation()
        var payload = extra
        payload["op"] = op
        payload["ip"] = device.ip
        payload["identifier"] = device.identifier
        payload["auth"] = device.auth
        if op == "pairStart" || op == "pairConfirm" {
            payload["clientID"] = try pairingID()
        }
        let data = try JSONSerialization.data(withJSONObject: payload)
        let result: Data = try await withCheckedThrowingContinuation { reply in
            DispatchQueue.global(qos: .userInitiated).async {
                // Rust borrows the request and owns the response. Neither
                // pointer escapes this scope, including on a failed request.
                let response = data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Data? in
                    guard let value = viziog_call(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count) else {
                        return nil
                    }
                    defer { viziog_free(value) }
                    return Data(bytes: value, count: strlen(value))
                }
                if let response { reply.resume(returning: response) }
                else { reply.resume(throwing: DeviceError("The SmartCast engine stopped unexpectedly.")) }
            }
        }
        guard let json = try? JSONSerialization.jsonObject(with: result) as? [String: Any] else {
            throw DeviceError("The SmartCast engine returned an incomplete response.")
        }
        guard json["ok"] as? Bool == true else {
            throw DeviceError(json["error"] as? String ?? "Couldn’t contact the soundbar.", code: json["code"] as? String ?? "device")
        }
        return json
    }
}
