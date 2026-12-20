import SwiftUI

struct Room: View {
    @EnvironmentObject var model: Controller
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let select: (Setting) -> Void
    @State private var pins = true

    var body: some View {
        Image("Room").resizable().aspectRatio(1.5, contentMode: .fit).accessibilityHidden(true)
            .overlay {
                GeometryReader { frame in
                    let size = frame.size
                    if pins {
                        marker(.center, "Center", size, 0.497, 0.305)
                        marker(.subwoofer, "Sub", size, 0.781, 0.341)
                        marker(.rear, "Rear L", size, 0.111, 0.588, side: -1)
                        marker(.rear, "Rear R", size, 0.889, 0.588, side: 1)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                HStack(spacing: 0) {
                    Menu {
                        Picker("Source", selection: Binding(get: { model.text(.input) },
                            set: { model.change(.input, to: .text($0)) })) {
                                ForEach(model.inputs, id: \.self) { input in Text(input).tag(input) }
                        }
                        Button("Pair Bluetooth device", systemImage: "wave.3.right") {
                            model.confirmBluetooth = true
                        }.disabled(model.isDemo || model.writing)
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "cable.connector")
                            Text(model.text(.input)).lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down").font(.caption2.bold())
                        }.font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12).frame(height: 32)
                        .background(.ultraThinMaterial, in: Capsule()).frame(minHeight: 44)
                    }.accessibilityLabel("Input, " + model.text(.input)).accessibilityIdentifier("remote.input")
                    Spacer()
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { pins.toggle() }
                    } label: {
                        Image(systemName: pins ? "eye" : "eye.slash").font(.subheadline.weight(.semibold))
                            .frame(width: 32, height: 32).background(.ultraThinMaterial, in: Circle())
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel(pins ? "Hide speaker labels" : "Show speaker labels")
                }.foregroundStyle(.white).buttonStyle(.plain).padding(.leading, 12).padding(.trailing, 6).padding(.bottom, 1)
            }
    }

    private func marker(_ key: Setting, _ name: String, _ size: CGSize, _ x: CGFloat, _ y: CGFloat, side: CGFloat = 0) -> some View {
        let rear = side != 0
        let value = model.displayLevel(key)
        let balance = side * model.displayLevel(.balance)
        let silent = !model.enabled(.surround) && (rear || (key == .center && model.text(.eq) == "Music"))
        let active = model.preview.drag?.key == key || (rear && model.preview.drag?.key == .balance)
        let radius = silent ? 7 : max(8, 18 + 0.8 * value + 0.7 * balance + (active ? 3 : 0))
        let tone: Color = silent ? .dim : .ember
        let origin = CGPoint(x: x * size.width, y: y * size.height)
        let labelX = min(size.width - 47, max(47, origin.x))
        let labelY = rear ? min(origin.y + 34, size.height - 56) : origin.y - 34
        let label = silent ? "Off" : key.display(Int(value.rounded()))
        return ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: origin)
                path.addLine(to: CGPoint(x: labelX, y: labelY))
            }.stroke(tone.opacity(0.86), lineWidth: 1)
            ZStack {
                Circle().fill(RadialGradient(colors: [tone.opacity(0.58),tone.opacity(0)],
                                              center: .center, startRadius: 1, endRadius: radius * 1.7))
                    .frame(width: radius * 3.4, height: radius * 3.4)
                Circle().stroke(tone.opacity(active ? 0.95 : 0.48), lineWidth: 1).frame(width: radius * 2, height: radius * 2)
                Circle().fill(tone).frame(width: 10, height: 10).overlay(Circle().stroke(.white, lineWidth: 1.5))
            }.position(origin).allowsHitTesting(false)
            Button { select(key) } label: {
                HStack(spacing: 5) {
                    Text(name)
                    Text(label).monospacedDigit().foregroundStyle(tone)
                }.font(.system(size: 12, weight: .semibold)).padding(.horizontal, 9).frame(height: 25)
                    .background(.black.opacity(0.84), in: Capsule())
                    .overlay { Capsule().strokeBorder(active ? tone : .white.opacity(0.21)) }
                    .padding(.top, rear ? abs(labelY - origin.y) : 0)
                    .padding(.bottom, rear ? 0 : abs(labelY - origin.y))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel(name + ", " + label)
                .accessibilityHint("Tune this speaker")
                .accessibilityIdentifier("room." + name)
                .position(x: labelX, y: (labelY + origin.y)/2)
        }.animation(active || reduceMotion ? nil : .easeOut(duration: 0.23), value: radius)
    }
}
