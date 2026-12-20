import SwiftUI

extension Color {
    static let ember = Color(red: 1, green: 0.58, blue: 0.29)
    static let panel = Color(white: 0.115)
    static let canvas = Color(red: 0.066, green: 0.066, blue: 0.074)
    static let dim = Color(white: 0.65)
    static let rule = Color.white.opacity(0.09)
    static let mintLight = Color(red: 0.40, green: 0.84, blue: 0.62)
}

struct PanelStyle: ViewModifier {
    var radius: CGFloat
    func body(content: Content) -> some View {
        content.background(Color.panel, in: RoundedRectangle(cornerRadius: radius))
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(Color.rule, lineWidth: 1) }
    }
}
extension View {
    func panel(_ radius: CGFloat = 19) -> some View { modifier(PanelStyle(radius: radius)) }
}


extension Preset {
    var accent: Color {
        switch id {
        case "balanced": .ember
        case "cinema": Color(red: 0.68, green: 0.60, blue: 1)
        case "dialogue": Color(red: 0.42, green: 0.83, blue: 0.88)
        case "music": .mintLight
        case "night": Color(red: 0.53, green: 0.69, blue: 1)
        default: .ember
        }
    }
    var volumeLabel: String? {
        if case .number(let n) = mix[.volume] { return String(n) }
        return nil
    }
    var summary: String {
        let order = [Setting.eq] + Setting.levels + Setting.modes + [.volume]
        return order.compactMap { key in
            guard let value = mix[key] else { return nil }
            switch value {
            case .number(let n): return key.label + " " + key.display(n)
            case .text(let s): return key.label + " " + s
            }
        }.joined(separator: "  ·  ")
    }
}

extension Binding where Value == Bool {
    static func presenting<T>(_ item: Binding<T?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }
}
