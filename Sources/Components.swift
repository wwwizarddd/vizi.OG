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

struct PressStyle: ButtonStyle {
    var tint: Color = .white
    func makeBody(configuration: Configuration) -> some View {
        HoverView(label: configuration.label, pressed: configuration.isPressed, tint: tint)
    }

    struct HoverView: View {
        var label: ButtonStyleConfiguration.Label
        var pressed: Bool
        var tint: Color
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false
        var body: some View {
            label.contentShape(Rectangle())
                .background(tint.opacity(pressed ? 0.12 : (hover && enabled ? 0.075 : 0)), in: RoundedRectangle(cornerRadius: 9))
                .scaleEffect(pressed ? 0.97 : 1)
                .opacity(enabled ? 1 : 0.44)
                .onHover { hover = $0 }
                .animation(.easeOut(duration: 0.12), value: pressed)
        }
    }
}

struct SymbolButton: View {
    let icon: String
    let name: String
    var size: CGFloat = 32
    var fontSize: CGFloat = 15
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: fontSize, weight: .medium))
                .frame(width: size, height: size)
        }.buttonStyle(PressStyle()).help(name).accessibilityLabel(name)
    }
}

struct Brand: View {
    var body: some View {
        HStack(spacing: 2.6) {
            ForEach(Array([10,20,28,17,9].enumerated()), id: \.offset) { _, height in
                Capsule().frame(width: 3.8, height: CGFloat(height))
            }
        }.foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.74, blue: 0.38), Color.ember, .orange], startPoint: .topLeading, endPoint: .bottomTrailing))
         .accessibilityHidden(true)
    }
}

/// Point changes share a visual preview. Only release sends an audio change.
struct LevelTrack: View {
    let key: Setting
    var active: Bool = true
    var large = false
    @EnvironmentObject private var model: Controller
    @State private var owner = UUID()
    @GestureState private var dragging = false
    @State private var over = false
    @State private var pointerFocus = false
    @FocusState private var focus: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.scenePhase) private var phase

    private var value: Int { model.displayNumber(key) }
    private var range: ClosedRange<Int> { key.range }
    private func location(_ n: CGFloat, width: CGFloat) -> CGFloat {
        (n - CGFloat(range.lowerBound)) / CGFloat(range.upperBound - range.lowerBound) * width
    }
    private func level(at x: CGFloat, width: CGFloat, diameter: CGFloat) -> CGFloat {
        let fraction = min(1, max(0, (x - diameter / 2) / width))
        return CGFloat(range.lowerBound) + fraction * CGFloat(range.upperBound - range.lowerBound)
    }
    private func adjust(_ amount: Int) {
        guard enabled, model.preview.drag == nil else { return }
        pointerFocus = false
        model.step(key, amount)
    }
    private func cancelDrag() { model.preview.cancel(owner: owner) }

    var body: some View {
        HStack(spacing: large ? 14 : 9) {
            GeometryReader { proxy in
                let diameter: CGFloat = large ? 15 : 13
                let width = max(1, proxy.size.width - diameter)
                let pos = location(model.displayLevel(key), width: width)
                let zero = location(0, width: width)
                let thickness: CGFloat = large ? 6 : 4
                let color = active ? Color.ember : Color.dim
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.16)).frame(width: width, height: thickness)
                        .offset(x: diameter/2)
                    Capsule().fill(color).frame(width: abs(pos-zero), height: thickness)
                        .offset(x: min(zero,pos)+diameter/2)
                    if range.lowerBound < 0 {
                        Rectangle().fill(.white.opacity(0.35)).frame(width: 1, height: 10)
                            .offset(x: zero+diameter/2)
                    }
                    Circle()
                        .fill(over || dragging || large ? color : .white)
                        .overlay { Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1) }
                        .overlay {
                            if focus && !pointerFocus && !dragging {
                                Circle().stroke(color, lineWidth: 1.5).padding(-4)
                            }
                        }
                        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                        .frame(width: diameter, height: diameter)
                        .scaleEffect(dragging || over ? 1.14 : 1)
                        .offset(x: pos)
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
                .contentShape(Rectangle())
                .onHover { over = $0 }
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($dragging) { _, state, _ in state = true }
                    .onChanged { gesture in
                        guard enabled, model.ready else { return }
                        if model.preview.drag?.owner != owner {
                            pointerFocus = true
                            focus = true
                        }
                        let position = level(at: gesture.location.x, width: width, diameter: diameter)
                        model.preview.move(key, to: position, owner: owner)
                    }
                    .onEnded { gesture in
                        guard enabled else { cancelDrag(); return }
                        let position = level(at: gesture.location.x, width: width, diameter: diameter)
                        model.finishDrag(owner: owner, at: position)
                    })
            }
            .frame(height: large ? 34 : 26)
            Text(key.display(value))
                .font(.system(size: large ? 20 : 13, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(value != 0 && active && !large ? Color.ember : Color.white)
                .lineLimit(1)
                .frame(width: large ? 38 : 33, alignment: .trailing)
        }
        .focusable().focused($focus).focusEffectDisabled()
        .onChange(of: focus) { if !focus { pointerFocus = false } }
        .onChange(of: dragging) { if !dragging { cancelDrag() } }
        .onChange(of: enabled) { if !enabled { cancelDrag() } }
        .onChange(of: phase) { if phase != .active { cancelDrag() } }
        .onDisappear { cancelDrag() }
        .onKeyPress(.leftArrow) { adjust(-1); return .handled }
        .onKeyPress(.rightArrow) { adjust(1); return .handled }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(key.label)
        .accessibilityValue(key.display(value))
        .accessibilityAdjustableAction { adjust($0 == .increment ? 1 : -1) }
        .help(key.hint)
    }
}

/// Kept outside the switch's label so a request for help can never toggle audio.
struct SettingInfo: View {
    let key: Setting
    @State private var open = false

    var body: some View {
        SymbolButton(icon: "info.circle", name: "About " + key.label, size: 23, fontSize: 13) {
            open = true
        }
        .foregroundStyle(Color.dim)
        .popover(isPresented: $open, arrowEdge: .leading) {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Text(key.label).font(.system(size: 17, weight: .semibold))
                    Spacer()
                    SymbolButton(icon: "xmark.circle.fill", name: "Close help", size: 22, fontSize: 17) {
                        open = false
                    }.foregroundStyle(Color.dim).keyboardShortcut(.cancelAction)
                }
                Text(key.hint).fixedSize(horizontal: false, vertical: true)
                if let tip = key.listeningTip {
                    Divider()
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "lightbulb").foregroundStyle(Color.ember)
                        Text(tip).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }.font(.system(size: 13)).lineSpacing(2).padding(18).frame(width: 296)
                .preferredColorScheme(.dark)
        }
    }
}

struct SoundControls: View {
    @EnvironmentObject var model: Controller
    @State private var askReset = false
    @State private var helpOpen = false
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("Sound controls").font(.system(size: 20, weight: .semibold))
                SymbolButton(icon: "questionmark.circle", name: "What do these controls do?", size: 23, fontSize: 13) { helpOpen = true }
                    .foregroundStyle(Color.dim)
                    .popover(isPresented: $helpOpen) { HelpGuide() }
                Spacer()
                Button { askReset = true } label: {
                    Label("Reset", systemImage: "arrow.counterclockwise").font(.system(size: 12, weight: .medium)).padding(6)
                }
                .buttonStyle(PressStyle()).foregroundStyle(Color.dim).disabled(!model.ready || model.writing)
                .alert("Reset sound controls?", isPresented: $askReset) {
                    Button("Reset") { model.reset() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Use Balanced and set rear balance and AV delay to zero. Volume, mute and input stay as they are.")
                }
            }
            Spacer(minLength: 9)
            HStack(spacing: 3) {
                ForEach(["Movie", "Music"], id: \.self) { eq in
                    let selected = model.text(.eq) == eq
                    Button { model.change(.eq, to: .text(eq)) } label: {
                        Label(eq, systemImage: eq == "Movie" ? "film" : "music.note")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(maxWidth: .infinity).frame(height: 31)
                            .background(selected ? Color(white: 0.235) : .clear, in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(selected ? .white : Color.dim)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityLabel(eq + " equalizer")
                }
            }.padding(3).background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 11))
                .disabled(!model.ready).help(Setting.eq.hint)
            Spacer(minLength: 10)
            VStack(spacing: 0) {
                ForEach(Setting.levels) { key in
                    HStack(spacing: 12) {
                        HStack(spacing: 3) {
                            Text(key.label).font(.system(size: 14, weight: .medium))
                                .help(key.hint + " Double-click the label to reset.")
                                .onTapGesture(count: 2) { model.change(key, to: .number(0)) }
                            if key == .delay { SettingInfo(key: key) }
                        }.frame(width: 96, alignment: .leading)
                        LevelTrack(key: key)
                            .disabled(!model.ready)
                    }.frame(maxHeight: .infinity)
                }
            }.frame(minHeight: 7*31, maxHeight: .infinity)
            Spacer(minLength: 10)
            Rectangle().fill(Color.rule).frame(height: 1)
            Spacer(minLength: 8)
            VStack(spacing: 0) {
                ForEach(Setting.modes) { key in
                    HStack(spacing: 0) {
                        Image(systemName: key == .surround ? "hifispeaker.2" : key == .truVolume ? "waveform" : "moon")
                            .font(.system(size: 15)).foregroundStyle(Color.dim).frame(width: 19)
                            .padding(.trailing, 10).accessibilityHidden(true)
                        Text(key.label).font(.system(size: 14, weight: .medium))
                            .padding(.trailing, 4).help(key.hint)
                        SettingInfo(key: key)
                        Spacer()
                        Toggle(key.label, isOn: Binding(get: { model.enabled(key) }, set: { value in
                            model.change(key, to: .text(value ? "On" : "Off"))
                        })).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            .tint(Color.ember).help(key.hint).disabled(!model.ready)
                    }.frame(maxHeight: .infinity)
                }
            }
            .frame(minHeight: 3*33, maxHeight: 129)
        }.padding(.horizontal, 25).padding(.top, 22).padding(.bottom, 15).panel()
    }
}

struct HelpGuide: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tune by ear").font(.title2.bold())
            ForEach(Setting.levels + Setting.modes) { key in
                HStack(alignment: .top, spacing: 8) {
                    Text(key.label).fontWeight(.medium).frame(width: 110, alignment: .leading)
                    Text(key.hint).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            Text("For a single step, focus a slider and use the arrow keys. Double-click a level’s name to return it to zero.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.font(.system(size: 13)).padding(22).frame(width: 430).preferredColorScheme(.dark)
    }
}
