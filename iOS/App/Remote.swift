import SwiftUI
import UIKit

// A directional recognizer lets the native sliders own horizontal drags.
// A SwiftUI DragGesture on the whole list can cancel a UISlider mid-touch.
private struct TuningSwipe: UIViewRepresentable {
    let expanded: Bool
    let move: (CGFloat) -> Void
    let end: (CGFloat, CGFloat) -> Void

    func makeUIView(context: Context) -> Sensor { Sensor() }
    func updateUIView(_ sensor: Sensor, context: Context) { sensor.swipe = self }
    static func dismantleUIView(_ sensor: Sensor, coordinator: ()) { sensor.detach() }

    final class Sensor: UIView, UIGestureRecognizerDelegate {
        var swipe: TuningSwipe?
        private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
        override func didMoveToWindow() {
            super.didMoveToWindow()
            detach()
            guard window != nil else { return }
            // Scope this to the list containing this background, never to a
            // window or another sheet. The toolbar also provides a button.
            var parent = superview
            while let view = parent {
                if let list = view as? UIScrollView {
                    pan.delegate = self
                    pan.maximumNumberOfTouches = 1
                    list.addGestureRecognizer(pan)
                    return
                }
                parent = view.superview
            }
        }
        func detach() { pan.view?.removeGestureRecognizer(pan) }
        override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let swipe, let list = pan.view as? UIScrollView else { return false }
            let velocity = pan.velocity(in: window)
            guard abs(velocity.y) > 1.35 * abs(velocity.x) else { return false }
            if swipe.expanded {
                return velocity.y > 0 && list.contentOffset.y <= 1 - list.adjustedContentInset.top
            }
            return velocity.y < 0
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            other === (pan.view as? UIScrollView)?.panGestureRecognizer
        }
        @objc private func drag(_ recognizer: UIPanGestureRecognizer) {
            let dy = recognizer.translation(in: window).y
            switch recognizer.state {
            case .changed, .began: swipe?.move(dy)
            case .ended: swipe?.end(dy, recognizer.velocity(in: window).y)
            case .cancelled, .failed: swipe?.end(0, 0)
            default: break
            }
        }
    }
}

struct Remote: View {
    @EnvironmentObject private var model: Controller
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var library = false
    @State private var saving = false
    @State private var help: Setting?
    #if DEBUG
    @State private var tuning = ProcessInfo.processInfo.arguments.contains("--tune")
    @State private var expanded = ProcessInfo.processInfo.arguments.contains("--tune") && ProcessInfo.processInfo.arguments.contains("--expanded")
    #else
    @State private var tuning = false
    @State private var expanded = false
    #endif
    @State private var focus: Setting?
    @State private var selection = UUID()
    @State private var listDrag: CGFloat = 0
    @GestureState private var toolbarDrag: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            let roomHeight = geometry.size.width / 1.5
            let progress = roomFraction(distance: roomHeight + 58)
            ScrollViewReader { proxy in
                VStack(spacing: 0) {
                    header.frame(height: 58).frame(height: 58 * progress, alignment: .bottom)
                        .opacity(progress).clipped().allowsHitTesting(!expanded).accessibilityHidden(expanded)
                    deck(roomHeight: roomHeight, fraction: progress)
                    ScrollView {
                        VStack(spacing: 0) {
                            Color.clear.frame(height: 1).id("top")
                            if tuning {
                                Levels(help: $help)
                            } else {
                                presets
                            }
                        }.padding(.bottom, 18)
                            .background {
                                if tuning {
                                    TuningSwipe(expanded: expanded, move: { listDrag = $0 }, end: finishResize)
                                        .allowsHitTesting(false)
                                }
                            }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollDisabled(tuning && !expanded)
                    .contentShape(Rectangle())
                }
                .onChange(of: selection) { _, _ in
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.23)) {
                        if let focus { proxy.scrollTo(focus, anchor: .top) }
                        else { proxy.scrollTo("top", anchor: .top) }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .sheet(isPresented: $library) { PresetLibrary() }
        .sheet(isPresented: $saving) { SaveMix() }
        .sheet(item: $help) { Explanation(key: $0) }
        .alert("Pair a Bluetooth device?", isPresented: $model.confirmBluetooth) {
            Button("Start pairing") { model.bluetoothPair() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This can interrupt playback. Choose the soundbar in your device’s Bluetooth settings.") }
        .alert("Change the volume?", isPresented: .presenting($model.confirmPreset), presenting: model.confirmPreset) { item in
            Button("Keep current volume") { model.apply(item, includingVolume: false) }
            Button("Use volume " + (item.volumeLabel ?? "")) { model.apply(item, includingVolume: true) }
            Button("Cancel", role: .cancel) {}
        } message: { item in Text("“\(item.name)” includes a saved volume level.") }
        .alert("Raise volume?", isPresented: .presenting($model.confirmVolume), presenting: model.confirmVolume) { level in
            Button("Set to \(level)") { model.approveVolume(level) }
            Button("Cancel", role: .cancel) {}
        } message: { level in Text("This will increase the soundbar volume from \(model.number(.volume)) to \(level) out of \(Setting.volume.range.upperBound).") }
    }

    private var header: some View {
        HStack {
            Brand()
            Spacer()
            Button { model.connectionOpen = true } label: {
                HStack(spacing: 7) {
                    if model.writing { ProgressView().controlSize(.small) }
                    else { Circle().fill(model.isDemo ? Color.ember : .mintLight).frame(width: 7, height: 7) }
                    Text(model.isDemo ? "Offline preview" : model.writing ? "Saving" : "Connected")
                        .font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.78)
                    Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(Color.dim)
                }.padding(.horizontal, 12).frame(minHeight: 34)
                    .background(.white.opacity(0.065), in: Capsule()).frame(minHeight: 44)
            }.buttonStyle(.plain).disabled(model.writing).accessibilityIdentifier("remote.connection")
                .accessibilityHint("Open connection settings")
        }.padding(.top, 4).padding(.bottom, 10).padding(.horizontal, 2).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
    private var resizingAnimation: Animation? {
        reduceMotion ? nil : .snappy(duration: 0.30, extraBounce: 0)
    }

    // The room slides out of view, leaving a single live copy of every
    // control. Never resize for a horizontal slider drag or a list scroll.
    private func roomFraction(distance: CGFloat) -> CGFloat {
        let resting: CGFloat = expanded ? 0 : 1
        guard !reduceMotion else { return resting }
        return min(1, max(0, resting + (listDrag + toolbarDrag) / distance))
    }
    private var toolbarSwipe: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($toolbarDrag) { value, drag, _ in
                let delta = value.translation
                if abs(delta.height) > abs(delta.width) * 1.35 { drag = delta.height }
            }
            .onEnded { value in
                let delta = value.translation
                guard abs(delta.height) > abs(delta.width) * 1.35 else { return }
                finishResize(delta.height, value.velocity.height)
            }
    }
    private func finishResize(_ distance: CGFloat, _ velocity: CGFloat) {
        let direction: CGFloat = expanded ? 1 : -1
        let travel = direction * distance
        // Fast flicks sometimes begin and end in a single UIKit update.
        // Their velocity can be meaningful even when translation is zero.
        let speed = direction * velocity
        if tuning && (speed > 440 || (travel > 30 && speed > -160)) {
            setExpanded(!expanded)
        } else {
            withAnimation(resizingAnimation) { listDrag = 0 }
        }
    }
    private func setExpanded(_ open: Bool) {
        withAnimation(resizingAnimation) {
            listDrag = 0
            expanded = open
            focus = nil
            selection = UUID()
        }
    }
    private func deck(roomHeight: CGFloat, fraction: CGFloat) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                Room { key in switchTab(true, to: key) }
                    .frame(height: roomHeight)
                    .frame(height: roomHeight * fraction, alignment: .bottom)
                    .clipped().opacity(min(1, fraction * 3))
                    .allowsHitTesting(!expanded).accessibilityHidden(expanded)
                volumeStrip
            }.panel(22)
            HStack(spacing: 0) {
                tab("Presets", false).padding(.trailing, 14)
                tab("Tune", true)
                if tuning {
                    Button { setExpanded(!expanded) } label: {
                        Image(systemName: expanded ? "chevron.down" : "chevron.up")
                            .font(.system(size: 13, weight: .bold)).foregroundStyle(Color.ember)
                            .frame(width: 28, height: 28)
                            .background(Color.ember.opacity(0.12), in: Circle())
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityLabel(expanded ? "Show room" : "Expand tuning")
                        .accessibilityHint(expanded ? "You can also swipe down here" : "You can also swipe up on the controls")
                        .accessibilityIdentifier(expanded ? "tune.collapse" : "tune.expand")
                }
                Spacer(minLength: 0)
                if !model.history.isEmpty {
                    tool("Undo", "arrow.uturn.backward", "remote.undo") { model.undo() }
                        .disabled(model.writing)
                }
                tool("Save current settings", "bookmark", "remote.save") { saving = true }
                    .disabled(model.writing)
                tool("Preset library", "books.vertical", "remote.library") { library = true }
            }.padding(.leading, 3).padding(.vertical, 6).dynamicTypeSize(...DynamicTypeSize.xLarge)
                .contentShape(Rectangle())
                .highPriorityGesture(toolbarSwipe, including: tuning ? .all : .subviews)
        }
    }

    private var volumeStrip: some View {
        HStack(spacing: 0) {
            Button { model.toggle(.mute) } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 19)).foregroundStyle(muted ? Color.ember : .white)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(muted ? "Unmute" : "Mute").accessibilityIdentifier("remote.mute")
            LevelControls(key: .volume)
            Text("\(model.displayNumber(.volume))")
                .monospacedDigit().font(.headline).lineLimit(1).minimumScaleFactor(0.7).frame(width: 38)
                .foregroundStyle(muted ? Color.dim : .white).accessibilityHidden(true)
        }.padding(.horizontal, 7).padding(.vertical, 6)
    }
    private var muted: Bool { model.enabled(.mute) }
    private func switchTab(_ tune: Bool, to key: Setting? = nil) {
        if !tune && expanded { setExpanded(false) }
        tuning = tune
        focus = key
        selection = UUID()
    }
    private func tab(_ title: String, _ selected: Bool) -> some View {
        Button { switchTab(selected) } label: {
            Text(title).font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.72)
                .foregroundStyle(tuning == selected ? .white : Color.dim)
                .frame(minWidth: 44, minHeight: 44)
                .overlay(alignment: .bottom) {
                    if tuning == selected { Capsule().fill(Color.ember).frame(height: 3) }
                }
        }.buttonStyle(.plain).accessibilityIdentifier("tab." + title)
            .accessibilityAddTraits(tuning == selected ? .isSelected : [])
    }
    private func tool(_ label: String, _ icon: String, _ id: String, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: icon).font(.system(size: 18, weight: .medium))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(label).accessibilityIdentifier(id)
    }
    private var presets: some View {
        VStack(spacing: 16) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10),
                                     count: type.isAccessibilitySize ? 1 : 2), spacing: 10) {
                ForEach(model.saved + Preset.builtIns) { item in
                    let active = model.activePreset?.id == item.id
                    Button { model.apply(item) } label: {
                        tile(item.name, item.subtitle, item.symbol, item.accent, active)
                    }.buttonStyle(.plain).accessibilityIdentifier("mix." + item.id)
                        .accessibilityAddTraits(active ? [.isSelected] : [])
                }
                Button { saving = true } label: {
                    tile("Save mix", "Your settings", "plus", .dim, false)
                }.buttonStyle(.plain).disabled(model.writing).accessibilityIdentifier("mix.save")
            }
            Label("Tap a speaker in the room to tune it.", systemImage: "hand.tap")
                .font(.footnote).foregroundStyle(Color.dim).multilineTextAlignment(.center)
        }
    }
    private func tile(_ name: String, _ description: String, _ icon: String, _ color: Color, _ selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: icon).font(.system(size: 19, weight: .medium)).frame(height: 22)
                Spacer()
                if selected { Image(systemName: "checkmark.circle.fill").font(.body) }
            }.foregroundStyle(color).padding(.bottom, 5)
            Text(name).font(.headline).lineLimit(1).minimumScaleFactor(0.82)
            Text(description).font(.subheadline).foregroundStyle(Color.dim).lineLimit(1).minimumScaleFactor(0.80)
        }.padding(.horizontal, 15).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? color.opacity(0.12) : Color.panel, in: RoundedRectangle(cornerRadius: 17))
            .overlay { RoundedRectangle(cornerRadius: 17).strokeBorder(selected ? color.opacity(0.8) : Color.rule, lineWidth: 1) }
            .contentShape(Rectangle())
    }
}
