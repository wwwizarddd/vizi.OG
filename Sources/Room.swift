import SwiftUI

private enum Speaker: String, Identifiable, CaseIterable {
    case bar = "Center", sub = "Subwoofer", left = "Rear L", right = "Rear R"
    var id: Self { self }
    var setting: Setting {
        switch self { case .bar: .center; case .sub: .subwoofer; default: .rear }
    }
    // Normalized attachment points in Room.png, measured from its top left.
    var x: CGFloat {
        switch self { case .bar: 0.497; case .sub: 0.781; case .left: 0.111; case .right: 0.889 }
    }
    var y: CGFloat {
        switch self { case .bar: 0.305; case .sub: 0.341; default: 0.588 }
    }
    var rear: Bool { self == .left || self == .right }
    var icon: String {
        switch self { case .bar: "rectangle.center.inset.filled"; case .sub: "hifispeaker.fill"; default: "hifispeaker.2.fill" }
    }
}

private struct SpeakerEditor: View {
    let speaker: Speaker
    @EnvironmentObject private var model: Controller
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(speaker.rear ? "Rear speakers" : speaker == .bar ? "Center channel" : "Subwoofer", systemImage: speaker.icon)
                .font(.system(size: 17, weight: .semibold))
            Text(speaker.rear ? "The rear pair shares one level. Use balance to favor the left or right speaker." : speaker.setting.hint)
                .foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
            if speaker.rear && !model.enabled(.surround) {
                Button("Turn on surround sound") { model.toggle(.surround) }.buttonStyle(.borderedProminent)
            }
            ForEach(speaker.rear ? [Setting.rear, .balance] : [speaker.setting]) { key in
                HStack {
                    Text(key.label).fontWeight(.medium)
                    Spacer()
                    SymbolButton(icon: "minus", name: "Decrease " + key.label, size: 30, fontSize: 12) { model.step(key, -1) }
                        .disabled(model.displayNumber(key) <= key.range.lowerBound)
                    Text(key.display(model.displayNumber(key))).monospacedDigit().foregroundStyle(Color.ember)
                        .frame(width: 35).fontWeight(.semibold)
                    SymbolButton(icon: "plus", name: "Increase " + key.label, size: 30, fontSize: 12) { model.step(key, 1) }
                        .disabled(model.displayNumber(key) >= key.range.upperBound)
                }
                .padding(.leading, 10).padding(.trailing, 3).padding(.vertical, 4)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                if key == .balance {
                    VStack(spacing: 1) {
                        LevelTrack(key: .balance)
                        HStack {
                            Text("Left")
                            Spacer()
                            Button("Center") { model.change(.balance, to: .number(0)) }.buttonStyle(.plain).foregroundStyle(Color.ember)
                            Spacer()
                            Text("Right")
                        }.font(.caption).foregroundStyle(Color.dim).padding(.trailing, 40)
                    }
                }
            }
        }.font(.system(size: 13)).padding(18).frame(width: 282).preferredColorScheme(.dark).tint(Color.ember)
    }
}

private struct SpeakerTarget: View {
    let speaker: Speaker
    let scale: CGFloat
    @EnvironmentObject private var model: Controller
    @State private var edit = false
    @State private var hover = false
    private var enabled: Bool { !speaker.rear || model.enabled(.surround) }
    private var tint: Color { enabled ? .ember : Color(white: 0.7) }
    private var amount: CGFloat { model.displayLevel(speaker.setting) }
    private var value: String { enabled ? speaker.setting.display(Int(amount.rounded())) : "Off" }
    private var bias: CGFloat {
        guard speaker.rear else { return 0 }
        return model.displayLevel(.balance) * (speaker == .left ? -1 : 1)
    }
    private var emphasis: CGFloat {
        model.enabled(.mute) ? 0 : max(0, min(18, amount + bias)) / 18
    }
    private var followingPointer: Bool {
        guard let key = model.preview.drag?.key else { return false }
        return key == speaker.setting || (speaker.rear && key == .balance)
    }

    var body: some View {
        let gap: CGFloat = min(54, max(40, 47 * scale))
        let distance = speaker.rear ? gap : -gap
        Button { edit.toggle() } label: {
            ZStack {
                Rectangle().fill(.white.opacity(0.65)).frame(width: 1, height: gap - 12).offset(y: distance/2)
                if enabled {
                    Circle().fill(RadialGradient(colors: [tint.opacity(0.48 * emphasis), .clear], center: .center, startRadius: 4, endRadius: 47))
                        .frame(width: 96, height: 96)
                    ForEach(0..<3) { i in
                        let size = CGFloat(32 + i*15) + max(-8, (amount + bias) * 0.6) + emphasis * 9
                        let idle = i == 0 ? 0.27 : (i == 1 ? 0.54 : 0.26) * Double(emphasis)
                        Circle().stroke(tint.opacity(hover || edit ? 0.6 - Double(i)*0.14 : idle), lineWidth: 1)
                            .frame(width: size, height: size)
                    }
                }
                Circle().fill(.black.opacity(0.46)).frame(width: 22, height: 22)
                    .overlay { Circle().strokeBorder(.white.opacity(0.93), lineWidth: 1.5) }
                    .overlay { Circle().fill(tint).frame(width: 10, height: 10).shadow(color: tint, radius: 4) }
                    .shadow(color: .black.opacity(0.6), radius: 4, y: 1)
                HStack(spacing: 7) {
                    Text(speaker.rawValue).foregroundStyle(.white)
                    Text(value).foregroundStyle(tint).monospacedDigit()
                }
                .font(.system(size: scale < 0.9 ? 11 : 12, weight: .semibold))
                .padding(.horizontal, 11).frame(height: 28)
                .background(Color(white: 0.075).opacity(0.94), in: Capsule())
                .overlay { Capsule().strokeBorder(hover || edit ? tint : .white.opacity(0.28), lineWidth: 1) }
                .shadow(color: .black.opacity(0.45), radius: 6, y: 2)
                .fixedSize().offset(y: distance)
            }
            .frame(width: speaker.rear ? 90 : 120, height: 2*gap + 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .animation(.easeOut(duration: 0.16), value: hover)
        .animation(followingPointer ? nil : .easeOut(duration: 0.16), value: amount)
        .animation(followingPointer ? nil : .easeOut(duration: 0.16), value: bias)
        .animation(followingPointer ? nil : .easeOut(duration: 0.2), value: emphasis)
        .accessibilityLabel("Adjust " + speaker.rawValue).accessibilityValue(value)
        .popover(isPresented: $edit) { SpeakerEditor(speaker: speaker).environmentObject(model) }
        .help("Adjust " + (speaker.rear ? "rear level and balance" : speaker.setting.label.lowercased()))
    }
}

/// Channel values appear on the speaker pins. Show other adjustments in
/// the room only while the pointer is down, without covering the speakers.
private struct RoomAdjustment: View {
    @EnvironmentObject private var model: Controller

    var body: some View {
        if let drag = model.preview.drag, ![Setting.center, .subwoofer, .rear].contains(drag.key) {
            HStack(spacing: 9) {
                Text(drag.key.label)
                Text(drag.key.display(Int(drag.position.rounded())))
                    .foregroundStyle(Color.ember).monospacedDigit()
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 14).frame(height: 32)
            .background(Color(white: 0.075).opacity(0.94), in: Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(0.22)) }
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

struct Room: View {
    @EnvironmentObject var model: Controller
    @State private var hidden = false
    private static let artwork = NSImage(contentsOf: Bundle.main.url(forResource: "Room", withExtension: "png")!)!

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                let w = proxy.size.width
                let h = proxy.size.height
                let width = min(max(w, h*1.5), w*1.12, h*1.70)
                let height = width/1.5
                ZStack {
                    Color(white: 0.035)
                    Image(nsImage: Self.artwork)
                        .resizable()
                        .frame(width: width, height: height)
                        .overlay {
                            LinearGradient(colors: [.black.opacity(0.08), .clear, .clear, .black.opacity(0.24)], startPoint: .top, endPoint: .bottom)
                        }
                        .overlay {
                            if !hidden && model.ready {
                                ForEach(Speaker.allCases) { speaker in
                                    SpeakerTarget(speaker: speaker, scale: width/670)
                                        .position(x: min((width+w)/2 - 53, max((width-w)/2 + 53, width*speaker.x)), y: height*speaker.y)
                                }
                            }
                        }
                }.frame(width: w, height: h).clipped()
                    .overlay(alignment: .top) {
                        HStack {
                            Label("5.1", systemImage: "speaker.wave.2.fill").font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 11).frame(height: 30)
                                .background(.black.opacity(0.48), in: Capsule())
                                .overlay { Capsule().strokeBorder(.white.opacity(0.16)) }
                            Spacer()
                            SymbolButton(icon: hidden ? "eye.slash" : "eye", name: hidden ? "Show speaker controls" : "Hide speaker controls", size: 32, fontSize: 14) {
                                withAnimation(.easeInOut(duration: 0.18)) { hidden.toggle() }
                            }
                            .background(.black.opacity(0.48), in: Circle()).overlay { Circle().strokeBorder(.white.opacity(0.16)) }
                        }
                        .padding(17).foregroundStyle(.white.opacity(0.9))
                    }
                    .overlay(alignment: .bottom) {
                        if !hidden && model.ready { RoomAdjustment().padding(.bottom, 18) }
                    }
                    .overlay { if !model.ready { offline } }
            }
            Rectangle().fill(Color.rule).frame(height: 1)
            VolumeStrip().disabled(!model.ready)
        }.panel()
    }

    private var offline: some View {
        ZStack {
            Color.black.opacity(0.44)
            VStack(spacing: 13) {
                if model.checking { ProgressView().controlSize(.small) }
                else { Image(systemName: "wifi.slash").font(.title2).foregroundStyle(Color.ember) }
                Text(model.checking ? "Finding your soundbar…" : model.needsSetup ? "Connect your soundbar" : model.unreachable ? "Soundbar not found" : "Soundbar offline")
                    .font(.system(size: 18, weight: .semibold))
                if !model.checking || model.issue != nil {
                    Text(model.unreachable ? "Wake the soundbar and check that your Mac is on the same network. Your pairing is still saved." :
                        model.issue ?? "Already on your network or setting up for the first time? We’ll help you connect.")
                        .foregroundStyle(Color.dim).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 12) {
                        if !model.needsSetup {
                            Button("Try again") { Task { await model.refresh(force: true) } }.controlSize(.large).disabled(model.checking)
                        }
                        Button(model.needsSetup ? "Get started" : "Help me connect") { model.connectionOpen = true }.controlSize(.large).buttonStyle(.borderedProminent)
                    }
                }
            }.padding(24).frame(width: 340).panel(16)
        }
    }
}

struct VolumeStrip: View {
    @EnvironmentObject private var model: Controller
    private var muted: Bool { model.enabled(.mute) }
    var body: some View {
        HStack(spacing: 14) {
            SymbolButton(icon: muted ? "speaker.slash.fill" : "speaker.wave.2.fill", name: muted ? "Unmute" : "Mute", size: 38, fontSize: 19) {
                model.toggle(.mute)
            }.foregroundStyle(muted ? Color.ember : .white)
                .background(muted ? Color.ember.opacity(0.14) : .white.opacity(0.07), in: Circle())
            HStack(spacing: 4) {
                SymbolButton(icon: "minus", name: "Volume down", size: 24, fontSize: 12) { model.step(.volume, -1) }
                LevelTrack(key: .volume, active: !muted, large: true)
                SymbolButton(icon: "plus", name: "Volume up", size: 24, fontSize: 12) { model.step(.volume, 1) }
            }
            Rectangle().fill(Color.rule).frame(width: 1, height: 32)
            Menu {
                Section("Input") {
                    ForEach(model.inputs, id: \.self) { input in
                        Button { model.change(.input, to: .text(input)) } label: {
                            if input == model.text(.input) { Label(input, systemImage: "checkmark") }
                            else { Text(input) }
                        }
                    }
                }
                Divider()
                Button("Pair Bluetooth device…") { model.confirmBluetooth = true }
                    .disabled(model.isDemo || model.writing)
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "cable.connector").foregroundStyle(Color.dim).font(.system(size: 15))
                    Text(model.text(.input).isEmpty ? "Input" : model.text(.input))
                        .font(.system(size: 14, weight: .medium)).lineLimit(1)
                }
                .padding(.horizontal, 10).frame(minWidth: 113, minHeight: 35)
                .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
            }.fixedSize().menuStyle(.borderlessButton).menuIndicator(.visible).help(Setting.input.hint)
        }.padding(.horizontal, 20).frame(height: 80)
    }
}
