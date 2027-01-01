import Foundation
import SongPadModel
import SongPadUI
import SwiftUI
#if canImport(Darwin)
import Darwin
#endif
#if canImport(UIKit)
import UIKit
#endif

/// Monotonic uptime clock in nanoseconds matching `MonotonicClock` in `SongPadAudio`
/// so MIDI key timestamps align with `AudioRecorderEngine`'s frame anchors.
public enum CaptureClock: Sendable {
    public static func nowNanos() -> Int64 {
        #if canImport(Darwin)
        return Int64(bitPattern: clock_gettime_nsec_np(CLOCK_UPTIME_RAW))
        #else
        var ts = timespec()
        clock_gettime(CLOCK_MONOTONIC, &ts)
        return Int64(ts.tv_sec) * 1_000_000_000 + Int64(ts.tv_nsec)
        #endif
    }
}

public enum PianoKeySize: String, CaseIterable, Sendable, Equatable, Hashable {
    case small
    case medium
    case large

    public var label: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }

    public var whiteKeyWidth: CGFloat {
        switch self {
        case .small: return 36
        case .medium: return 46
        case .large: return 58
        }
    }
}

/// Pure keyboard geometry & pitch helpers (unit-testable without UIKit rendering).
public enum PianoKeyLayout: Sendable {
    public static let defaultVelocity: Int = 100
    public static let whitePitchClasses: Set<Int> = [0, 2, 4, 5, 7, 9, 11]
    public static let pitchNames: [String] = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    public static func whiteNotes(startNote: Int, octaves: Int) -> [Int] {
        guard octaves > 0 else { return [] }
        let endNote = startNote + 12 * octaves - 1
        return (startNote...endNote).filter { whitePitchClasses.contains((($0 % 12) + 12) % 12) }
    }

    public static func blackNotes(startNote: Int, octaves: Int) -> [Int] {
        guard octaves > 0 else { return [] }
        let endNote = startNote + 12 * octaves - 1
        return (startNote...endNote).filter { !whitePitchClasses.contains((($0 % 12) + 12) % 12) }
    }

    public static func noteLabel(for midiNote: Int) -> String {
        let pitchClass = ((midiNote % 12) + 12) % 12
        let octave = (midiNote / 12) - 1
        return "\(pitchNames[pitchClass])\(octave)"
    }

    public static func blackKeyCenterX(note: Int, whiteNotes: [Int], whiteKeyWidth: CGFloat) -> CGFloat {
        let precedingIndex = whiteNotes.lastIndex(where: { $0 < note }) ?? -1
        return CGFloat(precedingIndex + 1) * whiteKeyWidth
    }

    public static func noteAt(
        point: CGPoint,
        size: CGSize,
        whiteNotes: [Int],
        blackNotes: [Int]
    ) -> Int? {
        guard !whiteNotes.isEmpty, size.width > 0, size.height > 0 else { return nil }
        guard point.x >= 0, point.x <= size.width, point.y >= 0, point.y <= size.height else {
            return nil
        }
        let whiteKeyWidth = size.width / CGFloat(whiteNotes.count)
        let blackKeyWidth = whiteKeyWidth * 0.62
        let blackKeyHeight = size.height * 0.60

        if point.y <= blackKeyHeight {
            for note in blackNotes {
                let centerX = blackKeyCenterX(note: note, whiteNotes: whiteNotes, whiteKeyWidth: whiteKeyWidth)
                if point.x >= centerX - blackKeyWidth / 2 && point.x <= centerX + blackKeyWidth / 2 {
                    return note
                }
            }
        }

        let rawIndex = Int(point.x / whiteKeyWidth)
        let clampedIndex = min(max(rawIndex, 0), whiteNotes.count - 1)
        return whiteNotes[clampedIndex]
    }
}

/// Complete docked piano keyboard with Key Size & Octave controls and multi-touch glissando/polyphony surface.
public struct PianoKeyboardView: View {
    @Environment(\.semanticColors) private var colors

    private let startNote: Int
    private let octaves: Int
    private let keySize: PianoKeySize
    private let keyHeight: CGFloat
    private let fillWidth: Bool
    private let onKeyDown: (Int, Int, Int64) -> Void
    private let onKeyUp: (Int, Int64) -> Void

    public init(
        startNote: Int = 48,
        octaves: Int = 2,
        keySize: PianoKeySize = .medium,
        keyHeight: CGFloat = 148,
        fillWidth: Bool = false,
        onKeyDown: @escaping (Int, Int, Int64) -> Void,
        onKeyUp: @escaping (Int, Int64) -> Void
    ) {
        self.startNote = startNote
        self.octaves = octaves
        self.keySize = keySize
        self.keyHeight = keyHeight
        self.fillWidth = fillWidth
        self.onKeyDown = onKeyDown
        self.onKeyUp = onKeyUp
    }

    public var body: some View {
        let whiteNotes = PianoKeyLayout.whiteNotes(startNote: startNote, octaves: octaves)
        let totalWidth = keySize.whiteKeyWidth * CGFloat(max(1, whiteNotes.count))

        Group {
            #if canImport(UIKit)
            PianoKeyboardContainerRepresentable(
                startNote: startNote,
                octaves: octaves,
                minContentWidth: totalWidth,
                keyHeight: keyHeight,
                fillWidth: fillWidth,
                colors: colors,
                onKeyDown: onKeyDown,
                onKeyUp: onKeyUp
            )
            #else
            RoundedRectangle(cornerRadius: Radii.sm)
                .fill(colors.surface)
                .frame(height: keyHeight)
            #endif
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Piano keyboard, \(PianoKeyLayout.noteLabel(for: startNote)) to \(PianoKeyLayout.noteLabel(for: startNote + 12 * octaves - 1))")
    }
}

/// Top control bar above `PianoKeyboardView` with Key Size (`Small`/`Medium`/`Large`) and Octave steppers.
public struct PianoControlsBar: View {
    @Environment(\.semanticColors) private var colors

    @Binding private var keySize: PianoKeySize
    @Binding private var octaveShift: Int
    private let octavesShown: Int

    public init(
        keySize: Binding<PianoKeySize>,
        octaveShift: Binding<Int>,
        octavesShown: Int = 2
    ) {
        self._keySize = keySize
        self._octaveShift = octaveShift
        self.octavesShown = octavesShown
    }

    private var rangeLabel: String {
        let baseOct = 3 + octaveShift
        return "C\(baseOct)–B\(baseOct + octavesShown - 1)"
    }

    public var body: some View {
        HStack {
            HStack(spacing: 6) {
                Text("KEYS")
                    .font(SongPadFonts.body(size: 10, weight: .bold, relativeTo: .caption2))
                    .tracking(0.6)
                    .foregroundStyle(colors.textSecondary)

                PianoPillStepper(
                    value: keySize.label,
                    canDecrement: keySize != .small,
                    canIncrement: keySize != .large,
                    decrementLabel: "Smaller keys",
                    incrementLabel: "Larger keys",
                    onDecrement: stepKeySizeDown,
                    onIncrement: stepKeySizeUp
                )
            }

            Spacer()

            HStack(spacing: 6) {
                Text("OCTAVE")
                    .font(SongPadFonts.body(size: 10, weight: .bold, relativeTo: .caption2))
                    .tracking(0.6)
                    .foregroundStyle(colors.textSecondary)

                PianoPillStepper(
                    value: rangeLabel,
                    canDecrement: octaveShift > -2,
                    canIncrement: octaveShift < 2,
                    decrementLabel: "Lower octave",
                    incrementLabel: "Higher octave",
                    onDecrement: { if octaveShift > -2 { octaveShift -= 1 } },
                    onIncrement: { if octaveShift < 2 { octaveShift += 1 } }
                )
            }
        }
        .padding(.horizontal, 16)
    }

    private func stepKeySizeDown() {
        switch keySize {
        case .large: keySize = .medium
        case .medium: keySize = .small
        case .small: break
        }
    }

    private func stepKeySizeUp() {
        switch keySize {
        case .small: keySize = .medium
        case .medium: keySize = .large
        case .large: break
        }
    }
}

private struct PianoPillStepper: View {
    @Environment(\.semanticColors) private var colors

    let value: String
    let canDecrement: Bool
    let canIncrement: Bool
    let decrementLabel: String
    let incrementLabel: String
    let onDecrement: () -> Void
    let onIncrement: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onDecrement) {
                Text("−")
                    .font(SongPadFonts.body(size: 12, weight: .bold, relativeTo: .caption))
                    .foregroundStyle(canDecrement ? colors.text : colors.textTertiary)
                    .frame(width: 24, height: 24)
                    .background(colors.surface, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canDecrement)
            .accessibilityLabel(decrementLabel)

            Text(value)
                .font(SongPadFonts.body(size: 11, weight: .semibold, relativeTo: .caption2))
                .foregroundStyle(colors.text)
                .padding(.horizontal, 4)

            Button(action: onIncrement) {
                Text("+")
                    .font(SongPadFonts.body(size: 12, weight: .bold, relativeTo: .caption))
                    .foregroundStyle(canIncrement ? colors.text : colors.textTertiary)
                    .frame(width: 24, height: 24)
                    .background(colors.surface, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canIncrement)
            .accessibilityLabel(incrementLabel)
        }
        .padding(3)
        .background(colors.bg, in: Capsule())
        .overlay {
            Capsule().strokeBorder(colors.divider, lineWidth: 1)
        }
    }
}

#if canImport(UIKit)
private struct PianoKeyboardContainerRepresentable: UIViewRepresentable {
    let startNote: Int
    let octaves: Int
    let minContentWidth: CGFloat
    let keyHeight: CGFloat
    let fillWidth: Bool
    let colors: SemanticColors
    let onKeyDown: (Int, Int, Int64) -> Void
    let onKeyUp: (Int, Int64) -> Void

    func makeUIView(context: Context) -> PianoKeyboardContainerUIView {
        let container = PianoKeyboardContainerUIView()
        container.configure(
            startNote: startNote,
            octaves: octaves,
            minContentWidth: minContentWidth,
            keyHeight: keyHeight,
            fillWidth: fillWidth,
            colors: colors,
            onKeyDown: onKeyDown,
            onKeyUp: onKeyUp
        )
        return container
    }

    func updateUIView(_ uiView: PianoKeyboardContainerUIView, context: Context) {
        uiView.configure(
            startNote: startNote,
            octaves: octaves,
            minContentWidth: minContentWidth,
            keyHeight: keyHeight,
            fillWidth: fillWidth,
            colors: colors,
            onKeyDown: onKeyDown,
            onKeyUp: onKeyUp
        )
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: PianoKeyboardContainerUIView,
        context: Context
    ) -> CGSize? {
        let width = proposal.width ?? minContentWidth
        let effectiveWidth = fillWidth && width > minContentWidth ? width : minContentWidth
        let needsScroll = effectiveWidth > width + 0.5
        let extraHeight: CGFloat = needsScroll ? (PianoKeyboardContainerUIView.trackHeight + PianoKeyboardContainerUIView.trackSpacing) : 0
        return CGSize(width: width, height: keyHeight + extraHeight)
    }

    static func dismantleUIView(_ uiView: PianoKeyboardContainerUIView, coordinator: ()) {
        uiView.pianoView.releaseAllActiveNotes()
    }
}

@MainActor
private final class PianoScrollView: UIScrollView {
    weak var pianoView: MultiTouchPianoUIView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        delaysContentTouches = false
        canCancelContentTouches = false
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        bounces = true
        alwaysBounceVertical = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func touchesShouldCancel(in view: UIView) -> Bool {
        if let pianoView, view === pianoView || view.isDescendant(of: pianoView) {
            return false
        }
        return super.touchesShouldCancel(in: view)
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === panGestureRecognizer, pianoView?.hasActiveTouches == true {
            return false
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }
}

@MainActor
private final class PianoScrollTrackUIView: UIView {
    var colors: SemanticColors = .songPadLight {
        didSet {
            if oldValue != colors {
                setNeedsDisplay()
            }
        }
    }
    var contentWidth: CGFloat = 1 {
        didSet { setNeedsDisplay() }
    }
    var viewportWidth: CGFloat = 1 {
        didSet { setNeedsDisplay() }
    }
    var offsetX: CGFloat = 0 {
        didSet { setNeedsDisplay() }
    }
    var onRequestScrollX: (CGFloat) -> Void = { _ in }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isMultipleTouchEnabled = false
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        handleTouches(touches)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        handleTouches(touches)
    }

    private func handleTouches(_ touches: Set<UITouch>) {
        guard let touch = touches.first, bounds.width > 0, contentWidth > viewportWidth else { return }
        let trackRect = bounds.insetBy(dx: 16, dy: 2)
        guard trackRect.width > 0 else { return }
        let ratio = min(max(viewportWidth / contentWidth, 0.12), 1.0)
        let thumbWidth = max(24, trackRect.width * ratio)
        let usableTrack = max(1, trackRect.width - thumbWidth)
        let x = touch.location(in: self).x
        let fraction = min(max((x - trackRect.minX - thumbWidth / 2) / usableTrack, 0), 1)
        let maxOffset = max(0, contentWidth - viewportWidth)
        onRequestScrollX(fraction * maxOffset)
    }

    override func draw(_ rect: CGRect) {
        guard bounds.width > 0, bounds.height > 0, contentWidth > viewportWidth else { return }

        let trackRect = bounds.insetBy(dx: 16, dy: 2)
        guard trackRect.width > 0 else { return }

        let trackPath = UIBezierPath(roundedRect: trackRect, cornerRadius: trackRect.height / 2)
        uiColor(colors.raw.bg).setFill()
        trackPath.fill()
        uiColor(colors.raw.divider).setStroke()
        trackPath.lineWidth = 1
        trackPath.stroke()

        let ratio = min(max(viewportWidth / contentWidth, 0.12), 1.0)
        let thumbWidth = max(24, trackRect.width * ratio)
        let maxOffset = max(1, contentWidth - viewportWidth)
        let offsetRatio = min(max(offsetX / maxOffset, 0), 1)
        let thumbX = trackRect.minX + (trackRect.width - thumbWidth) * offsetRatio
        let thumbRect = CGRect(x: thumbX, y: trackRect.minY + 1, width: thumbWidth, height: max(2, trackRect.height - 2))
        let thumbPath = UIBezierPath(roundedRect: thumbRect, cornerRadius: thumbRect.height / 2)
        uiColor(colors.raw.accent).withAlphaComponent(0.7).setFill()
        thumbPath.fill()
    }

    private func uiColor(_ rgba: RGBA) -> UIColor {
        UIColor(red: rgba.r, green: rgba.g, blue: rgba.b, alpha: rgba.a)
    }
}

@MainActor
private final class PianoKeyboardContainerUIView: UIView, UIScrollViewDelegate {
    static let trackHeight: CGFloat = 14
    static let trackSpacing: CGFloat = 4

    let scrollView = PianoScrollView()
    let pianoView = MultiTouchPianoUIView()
    private let trackView = PianoScrollTrackUIView()

    private var minContentWidth: CGFloat = 1
    private var keyHeight: CGFloat = 148
    private var fillWidth: Bool = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        scrollView.pianoView = pianoView
        scrollView.delegate = self
        scrollView.addSubview(pianoView)
        addSubview(trackView)
        addSubview(scrollView)

        trackView.onRequestScrollX = { [weak self] targetX in
            guard let self else { return }
            self.scrollView.setContentOffset(CGPoint(x: targetX, y: 0), animated: false)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        startNote: Int,
        octaves: Int,
        minContentWidth: CGFloat,
        keyHeight: CGFloat,
        fillWidth: Bool,
        colors: SemanticColors,
        onKeyDown: @escaping (Int, Int, Int64) -> Void,
        onKeyUp: @escaping (Int, Int64) -> Void
    ) {
        let layoutChanged = self.minContentWidth != minContentWidth || self.keyHeight != keyHeight || self.fillWidth != fillWidth
        self.minContentWidth = minContentWidth
        self.keyHeight = keyHeight
        self.fillWidth = fillWidth
        trackView.colors = colors
        pianoView.configure(
            startNote: startNote,
            octaves: octaves,
            colors: colors,
            onKeyDown: onKeyDown,
            onKeyUp: onKeyUp
        )
        if layoutChanged {
            invalidateIntrinsicContentSize()
            setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let viewportWidth = max(1, bounds.width)
        let effectiveWidth = fillWidth && viewportWidth > minContentWidth ? viewportWidth : minContentWidth
        let needsScroll = effectiveWidth > viewportWidth + 0.5

        let topOffset: CGFloat
        if needsScroll {
            trackView.isHidden = false
            trackView.frame = CGRect(x: 0, y: 0, width: viewportWidth, height: Self.trackHeight)
            topOffset = Self.trackHeight + Self.trackSpacing
        } else {
            trackView.isHidden = true
            trackView.frame = .zero
            topOffset = 0
        }

        scrollView.isScrollEnabled = needsScroll
        scrollView.frame = CGRect(x: 0, y: topOffset, width: viewportWidth, height: keyHeight)
        scrollView.contentSize = CGSize(width: effectiveWidth, height: keyHeight)
        pianoView.frame = CGRect(x: 0, y: 0, width: effectiveWidth, height: keyHeight)

        let maxOffsetX = max(0, effectiveWidth - viewportWidth)
        if scrollView.contentOffset.x > maxOffsetX {
            scrollView.contentOffset.x = maxOffsetX
        }

        trackView.contentWidth = effectiveWidth
        trackView.viewportWidth = viewportWidth
        trackView.offsetX = scrollView.contentOffset.x
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        trackView.offsetX = scrollView.contentOffset.x
    }
}

@MainActor
private final class MultiTouchPianoUIView: UIView {
    private var startNote: Int = 48
    private var octaves: Int = 2
    private var whiteNotes: [Int] = PianoKeyLayout.whiteNotes(startNote: 48, octaves: 2)
    private var blackNotes: [Int] = PianoKeyLayout.blackNotes(startNote: 48, octaves: 2)
    private var colors: SemanticColors = .songPadLight
    private var onKeyDown: (Int, Int, Int64) -> Void = { _, _, _ in }
    private var onKeyUp: (Int, Int64) -> Void = { _, _ in }

    private var touchToNote: [ObjectIdentifier: Int] = [:]
    private var activeNoteCounts: [Int: Int] = [:]

    var hasActiveTouches: Bool {
        !touchToNote.isEmpty
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        isExclusiveTouch = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        startNote: Int,
        octaves: Int,
        colors: SemanticColors,
        onKeyDown: @escaping (Int, Int, Int64) -> Void,
        onKeyUp: @escaping (Int, Int64) -> Void
    ) {
        let rangeChanged = self.startNote != startNote || self.octaves != octaves
        if rangeChanged {
            releaseAllActiveNotes()
            self.startNote = startNote
            self.octaves = octaves
            self.whiteNotes = PianoKeyLayout.whiteNotes(startNote: startNote, octaves: octaves)
            self.blackNotes = PianoKeyLayout.blackNotes(startNote: startNote, octaves: octaves)
        }
        let colorsChanged = self.colors != colors
        self.colors = colors
        self.onKeyDown = onKeyDown
        self.onKeyUp = onKeyUp
        if rangeChanged || colorsChanged {
            setNeedsDisplay()
        }
    }

    func releaseAllActiveNotes() {
        guard !activeNoteCounts.isEmpty else {
            touchToNote.removeAll()
            return
        }
        let now = CaptureClock.nowNanos()
        let notes = Array(activeNoteCounts.keys)
        touchToNote.removeAll()
        activeNoteCounts.removeAll()
        for note in notes {
            onKeyUp(note, now)
        }
        setNeedsDisplay()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let now = CaptureClock.nowNanos()
        var changed = false
        for touch in touches {
            let point = touch.location(in: self)
            guard let note = PianoKeyLayout.noteAt(
                point: point,
                size: bounds.size,
                whiteNotes: whiteNotes,
                blackNotes: blackNotes
            ) else { continue }
            let id = ObjectIdentifier(touch)
            touchToNote[id] = note
            pressNote(note, eventTimeNanos: now)
            changed = true
        }
        if changed {
            setNeedsDisplay()
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        let now = CaptureClock.nowNanos()
        var changed = false
        for touch in touches {
            let id = ObjectIdentifier(touch)
            let point = touch.location(in: self)
            let nextNote = PianoKeyLayout.noteAt(
                point: point,
                size: bounds.size,
                whiteNotes: whiteNotes,
                blackNotes: blackNotes
            )
            let prevNote = touchToNote[id]
            if prevNote != nextNote {
                if let prevNote {
                    releaseNote(prevNote, eventTimeNanos: now)
                }
                if let nextNote {
                    touchToNote[id] = nextNote
                    pressNote(nextNote, eventTimeNanos: now)
                } else {
                    touchToNote.removeValue(forKey: id)
                }
                changed = true
            }
        }
        if changed {
            setNeedsDisplay()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        handleTouchEnd(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        handleTouchEnd(touches)
    }

    private func handleTouchEnd(_ touches: Set<UITouch>) {
        let now = CaptureClock.nowNanos()
        var changed = false
        for touch in touches {
            let id = ObjectIdentifier(touch)
            if let note = touchToNote.removeValue(forKey: id) {
                releaseNote(note, eventTimeNanos: now)
                changed = true
            }
        }
        if changed {
            setNeedsDisplay()
        }
    }

    private func pressNote(_ note: Int, eventTimeNanos: Int64) {
        let prevCount = activeNoteCounts[note] ?? 0
        activeNoteCounts[note] = prevCount + 1
        if prevCount == 0 {
            onKeyDown(note, PianoKeyLayout.defaultVelocity, eventTimeNanos)
        }
    }

    private func releaseNote(_ note: Int, eventTimeNanos: Int64) {
        guard let count = activeNoteCounts[note] else { return }
        if count <= 1 {
            activeNoteCounts.removeValue(forKey: note)
            onKeyUp(note, eventTimeNanos)
        } else {
            activeNoteCounts[note] = count - 1
        }
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), !whiteNotes.isEmpty else { return }
        let width = bounds.width
        let height = bounds.height
        let whiteKeyWidth = width / CGFloat(whiteNotes.count)
        let blackKeyWidth = whiteKeyWidth * 0.62
        let blackKeyHeight = height * 0.60
        let gap: CGFloat = 1.0
        let whiteRadius: CGFloat = 6.0
        let blackRadius: CGFloat = 5.0

        let whiteFill = UIColor(red: 244.0 / 255.0, green: 241.0 / 255.0, blue: 236.0 / 255.0, alpha: 1.0)
        let whitePressedFill = uiColor(colors.raw.accent100)
        let whitePressedBorder = uiColor(colors.raw.accent)
        let blackFill = uiColor(colors.raw.neutral900)
        let blackPressedFill = uiColor(colors.raw.accent)
        let borderColor = uiColor(colors.raw.divider)
        let labelColor = uiColor(colors.raw.textTertiary)
        let labelPressedColor = uiColor(colors.raw.accent800)

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let labelFont = UIFont.systemFont(ofSize: 9, weight: .bold)

        for (index, note) in whiteNotes.enumerated() {
            let x = CGFloat(index) * whiteKeyWidth + gap / 2.0
            let w = whiteKeyWidth - gap
            let keyRect = CGRect(x: x, y: 0, width: w, height: height)
            let isPressed = (activeNoteCounts[note] ?? 0) > 0

            let path = UIBezierPath(
                roundedRect: keyRect,
                byRoundingCorners: [.bottomLeft, .bottomRight],
                cornerRadii: CGSize(width: whiteRadius, height: whiteRadius)
            )
            (isPressed ? whitePressedFill : whiteFill).setFill()
            path.fill()

            (isPressed ? whitePressedBorder : borderColor).setStroke()
            path.lineWidth = 1.0
            path.stroke()

            let label = PianoKeyLayout.noteLabel(for: note) as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: labelFont,
                .foregroundColor: isPressed ? labelPressedColor : labelColor,
                .paragraphStyle: paragraph,
            ]
            let labelRect = CGRect(x: x, y: height - 18, width: w, height: 14)
            label.draw(in: labelRect, withAttributes: attrs)
        }

        for note in blackNotes {
            let centerX = PianoKeyLayout.blackKeyCenterX(note: note, whiteNotes: whiteNotes, whiteKeyWidth: whiteKeyWidth)
            let keyRect = CGRect(
                x: centerX - blackKeyWidth / 2.0,
                y: 0,
                width: blackKeyWidth,
                height: blackKeyHeight
            )
            let isPressed = (activeNoteCounts[note] ?? 0) > 0
            let path = UIBezierPath(
                roundedRect: keyRect,
                byRoundingCorners: [.bottomLeft, .bottomRight],
                cornerRadii: CGSize(width: blackRadius, height: blackRadius)
            )
            ctx.saveGState()
            (isPressed ? blackPressedFill : blackFill).setFill()
            path.fill()
            ctx.restoreGState()
        }
    }

    private func uiColor(_ rgba: RGBA) -> UIColor {
        UIColor(red: rgba.r, green: rgba.g, blue: rgba.b, alpha: rgba.a)
    }
}
#endif
