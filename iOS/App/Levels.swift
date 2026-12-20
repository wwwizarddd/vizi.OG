import SwiftUI
import UIKit

/// UISlider supplies native touch tracking and VoiceOver. Only a completed
/// gesture changes the soundbar. Interrupted touches discard their preview.
struct LevelSlider: UIViewRepresentable {
    @EnvironmentObject var model: Controller
    let key: Setting
    @Environment(\.isEnabled) var enabled

    @MainActor final class Coordinator: NSObject {
        let model: Controller
        let key: Setting
        let owner = UUID()
        init(model: Controller, key: Setting) { self.model = model; self.key = key }

        @objc func changed(_ sender: UISlider) {
            let position = CGFloat(sender.value)
            model.preview.move(key, to: position, owner: owner)
            if !sender.isTracking { end(sender) }
        }
        @objc func end(_ sender: UISlider) {
            model.finishDrag(owner: owner, at: CGFloat(sender.value))
            sender.value = Float(model.displayLevel(key))
        }
        @objc func cancel(_ sender: UISlider) {
            model.preview.cancel(owner: owner)
            sender.value = Float(model.number(key))
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(model: model, key: key) }
    func makeUIView(context: Context) -> UISlider {
        let slider = UISlider()
        slider.minimumValue = Float(key.range.lowerBound)
        slider.maximumValue = Float(key.range.upperBound)
        slider.minimumTrackTintColor = UIColor(Color.ember)
        slider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.18)
        slider.accessibilityIdentifier = "slider." + key.rawValue
        slider.accessibilityLabel = key.label
        slider.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.end(_:)), for: [.touchUpInside, .touchUpOutside])
        slider.addTarget(context.coordinator, action: #selector(Coordinator.cancel(_:)), for: .touchCancel)
        slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return slider
    }
    func updateUIView(_ slider: UISlider, context: Context) {
        slider.isEnabled = enabled
        if !slider.isTracking { slider.value = Float(model.displayLevel(key)) }
        slider.accessibilityValue = key.display(model.displayNumber(key))
    }
    static func dismantleUIView(_ view: UISlider, coordinator: Coordinator) { coordinator.cancel(view) }
}

/// Keep the hardware step controls and the drag track identical in both
/// layouts. An endpoint disables its button without shifting the slider.
struct LevelControls: View {
    @EnvironmentObject private var model: Controller
    let key: Setting

    var body: some View {
        HStack(spacing: 0) {
            step(-1)
            LevelSlider(key: key).frame(height: 44)
            step(1)
        }
    }

    private func step(_ delta: Int) -> some View {
        let canStep = key.range.contains(model.number(key) + delta)
        return Button { model.step(key, delta) } label: {
            Image(systemName: delta > 0 ? "plus" : "minus")
                .font(.system(size: key == .volume ? 15 : 13, weight: .semibold))
                .frame(width: 29, height: 29)
                .background(key == .volume ? Color.white.opacity(0.09) : .clear, in: Circle())
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .foregroundStyle(key == .volume ? Color.white : Color(white: 0.77))
            .disabled(!canStep)
            .accessibilityLabel((delta > 0 ? "Increase " : "Decrease ") + key.label)
            .accessibilityIdentifier(key.rawValue + (delta > 0 ? ".plus" : ".minus"))
    }
}

struct Levels: View {
    @EnvironmentObject var model: Controller
    @Environment(\.dynamicTypeSize) private var type
    @Binding var help: Setting?
    @ScaledMetric(relativeTo: .subheadline) private var labelWidth: CGFloat = 117

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            group("Speakers", [.center, .subwoofer, .rear, .balance])
            group("Tone", [.bass, .treble])
            modes
            group("Lip sync", [.delay])
            Button { model.reset() } label: {
                Label("Reset sound settings", systemImage: "arrow.counterclockwise")
                    .font(.callout.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
            }.foregroundStyle(Color.ember)
        }
    }

    private var modes: some View {
        VStack(alignment: .leading, spacing: 6) {
            heading("Listening modes")
            VStack(spacing: 0) {
                let layout = type >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                                              : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    title(.eq)
                    if type < .xxLarge { Spacer(minLength: 2) }
                    Picker("Equalizer", selection: Binding(get: { model.text(.eq) },
                        set: { model.change(.eq, to: .text($0)) })) {
                        Text("Movie").tag("Movie")
                        Text("Music").tag("Music")
                    }.pickerStyle(.segmented).fixedSize(horizontal: type < .xxLarge, vertical: true)
                        .accessibilityIdentifier("mode.eq")
                }.padding(.bottom, type >= .xxLarge ? 8 : 0)
                ForEach(Setting.modes) { key in
                    Divider()
                    HStack {
                        title(key)
                        Spacer(minLength: 4)
                        Toggle(key.label, isOn: Binding(get: { model.enabled(key) },
                            set: { model.change(key, to: .text($0 ? "On" : "Off")) }))
                        .labelsHidden().accessibilityIdentifier("mode." + key.rawValue)
                    }
                }
            }.padding(.horizontal, 14).padding(.vertical, 2).panel(16)
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.dim)
            .padding(.leading, 4).accessibilityAddTraits(.isHeader)
    }
    private func group(_ name: String, _ keys: [Setting]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            heading(name)
            VStack(spacing: 0) {
                ForEach(keys) { key in
                    VStack(spacing: 0) {
                        if key != keys.first { Divider().padding(.horizontal, 14) }
                        if type >= .xxLarge {
                            HStack {
                                title(key)
                                Spacer()
                                value(key)
                            }.padding(.horizontal, 14)
                            LevelControls(key: key)
                        } else {
                            HStack(spacing: 0) {
                                title(key, withValue: true)
                                    .frame(width: labelWidth, alignment: .leading)
                                LevelControls(key: key)
                            }.padding(.leading, 14).padding(.trailing, 2).frame(minHeight: 54)
                        }
                        if (key == .rear && !model.enabled(.surround)) ||
                            (key == .center && !model.enabled(.surround) && model.text(.eq) == "Music") {
                            Button("Turn on surround to hear this channel") { model.toggle(.surround) }
                                .font(.footnote).frame(minHeight: 44)
                        }
                    }.id(key)
                }
            }.panel(16)
        }
    }
    private func value(_ key: Setting) -> some View {
        Text(key.display(model.displayNumber(key))).monospacedDigit()
            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.ember)
    }
    private func title(_ key: Setting, withValue: Bool = false) -> some View {
        Button { help = key } label: {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(key.label).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                        .minimumScaleFactor(0.92)
                    Image(systemName: "info.circle").font(.caption).foregroundStyle(Color.dim)
                }
                if withValue { value(key) }
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("About " + key.label)
            .accessibilityIdentifier("info." + key.rawValue)
    }
}

struct Explanation: View {
    let key: Setting
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(key.hint).font(.title3.weight(.medium))
                    if let tip = key.listeningTip {
                        Text(tip).foregroundStyle(Color.dim).lineSpacing(4)
                    }
                }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
            }.navigationTitle(key.label).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
                .background(Color.canvas)
        }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
}
