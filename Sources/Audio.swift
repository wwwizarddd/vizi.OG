import Foundation

enum Setting: String, CaseIterable, Codable, Identifiable, Sendable {
    case bass, treble, center, subwoofer, rear = "surround_volume", balance = "surround_balance"
    case delay = "av_delay", volume, mute, input = "current_input", eq
    case surround = "surround_sound", truVolume = "truvolume", night = "night_mode"

    var id: Self { self }
    static let levels: [Setting] = [.bass, .treble, .center, .subwoofer, .rear, .balance, .delay]
    static let modes: [Setting] = [.surround, .truVolume, .night]
    static let presetKeys = Set(levels + modes + [.eq])
    var label: String {
        switch self {
        case .bass: "Bass"
        case .treble: "Treble"
        case .center: "Center"
        case .subwoofer: "Subwoofer"
        case .rear: "Rear level"
        case .balance: "Rear balance"
        case .delay: "AV delay"
        case .volume: "Volume"
        case .mute: "Mute"
        case .input: "Input"
        case .eq: "Equalizer"
        case .surround: "Surround sound"
        case .truVolume: "TruVolume"
        case .night: "Night mode"
        }
    }

    var hint: String {
        switch self {
        case .bass: "Adds warmth and weight to low notes."
        case .treble: "Brings out detail in speech, cymbals and strings."
        case .center: "Raise the center channel if voices get lost in the mix."
        case .subwoofer: "Controls the deep rumble from the subwoofer."
        case .rear: "Adjust both satellite speakers together."
        case .balance: "Move toward the quieter side to even out the rear speakers."
        case .delay: "If you hear speech before lips move, increase the delay one step at a time."
        case .volume: "Adjust the soundbar volume."
        case .mute: "Mute or unmute the soundbar."
        case .input: "Choose a source or start Bluetooth pairing."
        case .eq: "Movie emphasizes cinematic effects. Music is a starting point for songs."
        case .surround: "Include the rear speakers for a wider sound field."
        case .truVolume: "Smooth out volume changes between scenes, shows and ads."
        case .night: "Reduce low bass so less rumble travels through walls and floors."
        }
    }
    // Listening tips for the SB3851-D0. The mode descriptions follow the
    // model's Quick Start Guide, page 25 (see README for the manual).
    var listeningTip: String? {
        switch self {
        case .surround:
            "Try it for a movie with sounds coming from behind you. Turn it off to silence the rear speakers. With Music EQ, that also turns off the center channel for stereo with a subwoofer."
        case .truVolume:
            "Try it if you keep reaching for the remote during commercials. Leave it off when you want a film or song to keep the full contrast between quiet and loud passages."
        case .night:
            "Try it when someone nearby is sleeping. If voices and action scenes still vary too much in volume, turn on TruVolume as well."
        case .delay:
            "Watch a close-up of someone talking. If you hear each word first, raise the delay. If you see the lips move first, lower it. Zero adds no delay."
        default: nil
        }
    }
    var range: ClosedRange<Int> {
        switch self {
        case .volume: 0...100
        case .delay: 0...8
        default: -12...12
        }
    }
    func display(_ value: Int) -> String {
        if self == .balance && value != 0 { return value < 0 ? "L \(-value)" : "R \(value)" }
        return value > 0 && range.lowerBound < 0 ? "+\(value)" : String(value)
    }
    func accepts(_ value: AudioValue) -> Bool {
        switch (self, value) {
        case (.eq, .text(let v)): return ["Movie", "Music"].contains(v)
        case (.input, .text(let v)): return !v.isEmpty
        case (.surround, .text(let v)), (.night, .text(let v)), (.truVolume, .text(let v)), (.mute, .text(let v)):
            return ["On", "Off"].contains(v)
        case (_, .number(let v)): return (Self.levels.contains(self) || self == .volume) && range.contains(v)
        default: return false
        }
    }
}

enum AudioValue: Equatable, Codable, Sendable {
    case number(Int), text(String)
    var raw: Any {
        switch self { case .number(let v): v; case .text(let v): v }
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let n = try? c.decode(Int.self) { self = .number(n) } else { self = .text(try c.decode(String.self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self { case .number(let v): try c.encode(v); case .text(let v): try c.encode(v) }
    }
}
typealias Mix = [Setting: AudioValue]

extension Dictionary where Key == Setting, Value == AudioValue {
    var json: [String: AudioValue] { Dictionary<String, AudioValue>(uniqueKeysWithValues: map { ($0.key.rawValue, $0.value) }) }
    static func valid(_ pairs: [String: AudioValue]) -> Mix {
        var mix = Mix()
        for (name, value) in pairs {
            if let setting = Setting(rawValue: name), setting.accepts(value) { mix[setting] = value }
        }
        return mix
    }
    static var demo: Mix {
        var mix = Preset.builtIns[0].mix
        mix[.delay] = .number(0)
        mix[.balance] = .number(0)
        mix[.volume] = .number(16)
        mix[.mute] = .text("Off")
        mix[.input] = .text("Optical")
        return mix
    }
}

struct Preset: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var subtitle: String
    var symbol: String
    var values: [String: AudioValue]
    var mix: Mix { Mix.valid(values).filter { Setting.presetKeys.contains($0.key) || $0.key == .volume } }
    var isPersonal: Bool { !Self.builtIns.contains(where: { $0.id == id }) }

    static func custom(_ name: String, mix: Mix, includeVolume: Bool, id: String = UUID().uuidString) -> Preset {
        let audio = mix.filter { Setting.presetKeys.contains($0.key) || (includeVolume && $0.key == .volume) }
        return Preset(id: id, name: name, subtitle: "Saved mix", symbol: "bookmark.fill", values: audio.json)
    }
    // Starter mixes intentionally leave source, master volume, mute, lip sync and room balance alone.
    private static func build(_ id: String, _ name: String, _ detail: String, _ icon: String,
                              eq: String = "Movie", bass: Int = 0, treble: Int = 0, center: Int = 0,
                              sub: Int = 0, rear: Int = 0, surround: Bool = true,
                              level: Bool = false, night: Bool = false) -> Preset {
        let mix: Mix = [.eq: .text(eq), .bass: .number(bass), .treble: .number(treble),
                        .center: .number(center), .subwoofer: .number(sub), .rear: .number(rear),
                        .surround: .text(surround ? "On" : "Off"), .truVolume: .text(level ? "On" : "Off"),
                        .night: .text(night ? "On" : "Off")]
        return Preset(id: id, name: name, subtitle: detail, symbol: icon, values: mix.json)
    }
    static let builtIns = [
        build("balanced", "Balanced", "Even levels", "waveform"),
        build("cinema", "Cinema", "Full surround", "film", bass: 1, treble: 1, center: 2, sub: 2, rear: 3),
        build("dialogue", "Clear voice", "Crisp dialogue", "quote.bubble.fill", bass: -2, treble: 2, center: 4, sub: -2, rear: -2, level: true),
        build("music", "Music", "Warm stereo", "music.note", eq: "Music", bass: 2, treble: 1, sub: 1, surround: false),
        build("night", "Late night", "Softer peaks", "moon.stars.fill", bass: -3, center: 3, sub: -5, rear: -3, level: true, night: true)
    ]
}
