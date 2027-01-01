import SwiftUI

/// Buckets an arbitrary-length `peaks.wave` amplitude array into `barCount` peak maxima.
public func reducePeaks(_ peaks: [Float], barCount: Int) -> [Float] {
    guard barCount > 0 else { return [] }
    guard !peaks.isEmpty else { return Array(repeating: 0, count: barCount) }
    var out = Array(repeating: Float(0), count: barCount)
    let per = Float(peaks.count) / Float(barCount)
    for i in 0..<barCount {
        let start = Int(Float(i) * per)
        let end = min(peaks.count, max(start + 1, Int(Float(i + 1) * per)))
        var maxVal: Float = 0
        if start < end {
            for j in start..<end where peaks[j] > maxVal {
                maxVal = peaks[j]
            }
        }
        out[i] = maxVal
    }
    return out
}

/// Pure helper functions for waveform geometry & idle seeding (unit-testable without SwiftUI rendering).
public enum WaveformGeometry: Sendable {
    public static func idleWave(barCount: Int) -> [Float] {
        guard barCount > 0 else { return [] }
        return (0..<barCount).map { i in
            0.08 + 0.14 * (0.55 + 0.45 * sin(Float(i) / 5.0))
        }
    }

    public static func fallbackStaticWave(barCount: Int) -> [Float] {
        guard barCount > 0 else { return [] }
        return (0..<barCount).map { i in
            let raw = 0.20 + 0.45 * (0.55 + 0.45 * sin(Float(i) / 4.5))
            return min(max(raw, 0.12), 0.9)
        }
    }
}

/// Live waveform for the recording screen and inline transport bar.
/// Isolates 10 Hz amplitude stream state inside this leaf view so parent screens do not re-evaluate.
public struct LiveWaveform: View {
    @Environment(\.semanticColors) private var colors

    private let amplitudes: AsyncStream<Float>?
    private let streamID: String
    private let isRecording: Bool
    private let barCount: Int
    private let height: CGFloat

    @State private var ring: [Float]
    @State private var head: Int = 0

    public init(
        amplitudes: AsyncStream<Float>?,
        isRecording: Bool,
        streamID: String = "",
        barCount: Int = 64,
        height: CGFloat = Dimens.waveformHeight
    ) {
        self.amplitudes = amplitudes
        self.isRecording = isRecording
        self.streamID = streamID
        self.barCount = max(2, barCount)
        self.height = height
        self._ring = State(initialValue: WaveformGeometry.idleWave(barCount: max(2, barCount)))
    }

    public var body: some View {
        let waveColor = colors.accent.opacity(isRecording ? 0.65 : 0.45)
        let currentRing = ring
        let currentHead = head
        let count = barCount

        Canvas { context, size in
            let ringCount = currentRing.count
            drawOrganicWave(
                in: &context,
                size: size,
                count: count,
                color: waveColor
            ) { index in
                guard ringCount > 0 else { return 0.08 }
                return currentRing[(currentHead + index) % ringCount]
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .task(id: "\(streamID)-\(count)") {
            ring = WaveformGeometry.idleWave(barCount: count)
            head = 0
            guard let amplitudes else { return }
            for await amplitude in amplitudes {
                guard !Task.isCancelled else { break }
                let clamped = min(max(amplitude, 0.08), 1.0)
                let ringCount = ring.count
                guard ringCount > 0 else { continue }
                let writeIndex = head % ringCount
                ring[writeIndex] = clamped
                head = (writeIndex + 1) % ringCount
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isRecording ? "Live audio waveform" : "Audio waveform")
        .accessibilityValue(isRecording ? "Recording" : "Idle")
    }
}

/// Static waveform over precomputed `peaks.wave` data with progress clipping and tap/drag scrubbing.
public struct SeekableWaveform: View {
    @Environment(\.semanticColors) private var colors

    private let peaks: [Float]
    private let progress: Float
    private let onSeek: (Float) -> Void
    private let barCount: Int
    private let active: Bool
    private let showPlayhead: Bool
    private let height: CGFloat

    @State private var draggingProgress: Float?
    @State private var reducedPeaks: [Float] = []

    public init(
        peaks: [Float],
        progress: Float,
        onSeek: @escaping (Float) -> Void,
        barCount: Int = 64,
        active: Bool = true,
        showPlayhead: Bool = true,
        height: CGFloat = Dimens.waveformHeight
    ) {
        self.peaks = peaks
        self.progress = progress
        self.onSeek = onSeek
        self.barCount = max(2, barCount)
        self.active = active
        self.showPlayhead = showPlayhead
        self.height = height
    }

    private var displayedProgress: Float {
        min(max(draggingProgress ?? progress, 0), 1)
    }

    public var body: some View {
        let shown = displayedProgress
        let unplayedColor = colors.text.opacity(0.22)
        let playedColor = active ? colors.accent : colors.textTertiary
        let playheadColor = colors.accent700
        let bars = reducedPeaks.isEmpty ? WaveformGeometry.fallbackStaticWave(barCount: barCount) : reducedPeaks
        let count = barCount
        let shouldShowPlayhead = showPlayhead

        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            Canvas { context, size in
                drawOrganicWave(
                    in: &context,
                    size: size,
                    count: count,
                    color: unplayedColor
                ) { index in
                    guard index < bars.count else { return 0.12 }
                    return bars[index]
                }

                let cutoffX = min(max(size.width * CGFloat(shown), 0), size.width)
                var playedContext = context
                playedContext.clip(to: Path(CGRect(x: 0, y: 0, width: cutoffX, height: size.height)))
                drawOrganicWave(
                    in: &playedContext,
                    size: size,
                    count: count,
                    color: playedColor
                ) { index in
                    guard index < bars.count else { return 0.12 }
                    return bars[index]
                }

                if shouldShowPlayhead {
                    var line = Path()
                    line.move(to: CGPoint(x: cutoffX, y: 3))
                    line.addLine(to: CGPoint(x: cutoffX, y: max(3, size.height - 3)))
                    context.stroke(
                        line,
                        with: .color(playheadColor),
                        style: StrokeStyle(lineWidth: 2, lineCap: .round)
                    )
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let fraction = Float(min(max(value.location.x / width, 0), 1))
                        draggingProgress = fraction
                    }
                    .onEnded { value in
                        let fraction = Float(min(max(value.location.x / width, 0), 1))
                        draggingProgress = nil
                        onSeek(fraction)
                    }
            )
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .onAppear {
            recomputeReducedPeaks()
        }
        .onChange(of: peaks) { _, _ in
            recomputeReducedPeaks()
        }
        .onChange(of: barCount) { _, _ in
            recomputeReducedPeaks()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Seek waveform")
        .accessibilityValue("\(Int((shown * 100).rounded())) percent")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                onSeek(min(1, shown + 0.05))
            case .decrement:
                onSeek(max(0, shown - 0.05))
            @unknown default:
                break
            }
        }
    }

    private func recomputeReducedPeaks() {
        let raw = reducePeaks(peaks, barCount: barCount)
        if raw.allSatisfy({ $0 == 0 }) {
            reducedPeaks = WaveformGeometry.fallbackStaticWave(barCount: barCount)
        } else {
            reducedPeaks = raw
        }
    }
}

private func drawOrganicWave(
    in context: inout GraphicsContext,
    size: CGSize,
    count: Int,
    color: Color,
    amplitudeAt: (Int) -> Float
) {
    guard count > 1, size.width > 0, size.height > 0 else { return }
    let midY = size.height / 2
    let maxHalf = max(2, size.height / 2 - 2)
    let stepX = size.width / CGFloat(max(1, count - 1))

    var path = Path()
    for i in 0..<count {
        let x = CGFloat(i) * stepX
        let a = CGFloat(min(max(amplitudeAt(i), 0.06), 1.0))
        let y = midY - a * maxHalf
        if i == 0 {
            path.move(to: CGPoint(x: x, y: y))
        } else {
            path.addLine(to: CGPoint(x: x, y: y))
        }
    }
    for i in stride(from: count - 1, through: 0, by: -1) {
        let x = CGFloat(i) * stepX
        let a = CGFloat(min(max(amplitudeAt(i), 0.06), 1.0))
        let y = midY + a * maxHalf
        path.addLine(to: CGPoint(x: x, y: y))
    }
    path.closeSubpath()
    context.fill(path, with: .color(color))
}
