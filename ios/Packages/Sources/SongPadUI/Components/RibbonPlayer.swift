import SongPadModel
import SwiftUI

/// Compact floating bottom ribbon / glass-pill audio transport bar:
/// `[38pt circular accent Play/Pause] [Inline Scrubbable Waveform] [Tabular Time] [Optional Piano Notes Toggle] [✕ Close]`
///
/// The scrubbing waveform and tabular time readout are extracted into an isolated leaf subview
/// (`RibbonPlayheadLeaf`), and `ObservedRibbonPlayer` isolates live `PlaybackController` stream ticks
/// so parent screens do not re-evaluate on playhead updates.
public struct RibbonPlayer: View {
    @Environment(\.semanticColors) private var colors

    private let title: String
    private let subtitle: String?
    private let isPlaying: Bool
    private let progress: Float
    private let positionLabel: String
    private let peaks: [Float]
    private let onPlayPause: () -> Void
    private let onSeek: (Float) -> Void
    private let onDismiss: () -> Void
    private let hasPianoNotes: Bool
    private let isPianoNotesOpen: Bool
    private let onTogglePianoNotes: (() -> Void)?

    public init(
        title: String,
        subtitle: String? = nil,
        isPlaying: Bool,
        progress: Float,
        positionLabel: String,
        peaks: [Float],
        onPlayPause: @escaping () -> Void,
        onSeek: @escaping (Float) -> Void,
        onDismiss: @escaping () -> Void,
        hasPianoNotes: Bool = false,
        isPianoNotesOpen: Bool = false,
        onTogglePianoNotes: (() -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.isPlaying = isPlaying
        self.progress = progress
        self.positionLabel = positionLabel
        self.peaks = peaks
        self.onPlayPause = onPlayPause
        self.onSeek = onSeek
        self.onDismiss = onDismiss
        self.hasPianoNotes = hasPianoNotes
        self.isPianoNotesOpen = isPianoNotesOpen
        self.onTogglePianoNotes = onTogglePianoNotes
    }

    public var body: some View {
        GlassPill(
            minHeight: Dimens.ribbonHeight,
            horizontalPadding: 12,
            verticalPadding: 9,
            spacing: Spacing.sm
        ) {
            RibbonPlayPauseButton(
                title: title,
                isPlaying: isPlaying,
                onPlayPause: onPlayPause
            )

            RibbonPlayheadLeaf(
                peaks: peaks,
                progress: progress,
                positionLabel: positionLabel,
                onSeek: onSeek
            )

            if hasPianoNotes, let onTogglePianoNotes {
                RibbonPianoNotesButton(
                    isOpen: isPianoNotesOpen,
                    onToggle: onTogglePianoNotes
                )
            }

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(colors.text.opacity(0.55))
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close player")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(subtitle.map { "\(title), \($0)" } ?? title)
    }
}

/// Convenience wrapper subscribing directly to `PlaybackController.stateStream` inside its own
/// `@State` boundary so parent views (Library / Song Detail) never re-evaluate on playback ticks.
public struct ObservedRibbonPlayer: View {
    private let controller: PlaybackController
    private let takeId: String
    private let title: String
    private let subtitle: String?
    private let peaks: [Float]
    private let fallbackDurationMs: Int64
    private let hasPianoNotes: Bool
    private let isPianoNotesOpen: Bool
    private let onPlayPause: () -> Void
    private let onTogglePianoNotes: (() -> Void)?
    private let onDismiss: () -> Void

    @State private var playbackState: PlaybackState

    public init(
        controller: PlaybackController,
        takeId: String,
        title: String,
        subtitle: String? = nil,
        peaks: [Float],
        fallbackDurationMs: Int64 = 0,
        hasPianoNotes: Bool = false,
        isPianoNotesOpen: Bool = false,
        onPlayPause: @escaping () -> Void,
        onTogglePianoNotes: (() -> Void)? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.controller = controller
        self.takeId = takeId
        self.title = title
        self.subtitle = subtitle
        self.peaks = peaks
        self.fallbackDurationMs = fallbackDurationMs
        self.hasPianoNotes = hasPianoNotes
        self.isPianoNotesOpen = isPianoNotesOpen
        self.onPlayPause = onPlayPause
        self.onTogglePianoNotes = onTogglePianoNotes
        self.onDismiss = onDismiss
        self._playbackState = State(initialValue: controller.currentState)
    }

    private var metrics: (isPlaying: Bool, progress: Float, durationMs: Int64, positionMs: Int64) {
        switch playbackState {
        case .playing(let source, let pos, let dur) where source.takeId == takeId:
            let safeDur = max(dur, fallbackDurationMs)
            let p = safeDur > 0 ? Float(pos) / Float(safeDur) : 0
            return (true, min(max(p, 0), 1), safeDur, pos)
        case .paused(let source, let pos, let dur) where source.takeId == takeId:
            let safeDur = max(dur, fallbackDurationMs)
            let p = safeDur > 0 ? Float(pos) / Float(safeDur) : 0
            return (false, min(max(p, 0), 1), safeDur, pos)
        case .ended(let source, let dur) where source.takeId == takeId:
            let safeDur = max(dur, fallbackDurationMs)
            return (false, 1, safeDur, safeDur)
        default:
            return (false, 0, fallbackDurationMs, 0)
        }
    }

    public var body: some View {
        let current = metrics
        RibbonPlayer(
            title: title,
            subtitle: subtitle,
            isPlaying: current.isPlaying,
            progress: current.progress,
            positionLabel: DurationFormat.mmss(current.positionMs),
            peaks: peaks,
            onPlayPause: onPlayPause,
            onSeek: { fraction in
                let targetMs = Int64((Float(max(0, current.durationMs)) * min(max(fraction, 0), 1)).rounded())
                controller.seekTo(positionMs: targetMs)
            },
            onDismiss: onDismiss,
            hasPianoNotes: hasPianoNotes,
            isPianoNotesOpen: isPianoNotesOpen,
            onTogglePianoNotes: onTogglePianoNotes
        )
        .task(id: takeId) {
            playbackState = controller.currentState
            for await state in controller.stateStream {
                guard !Task.isCancelled else { break }
                if playbackState != state {
                    playbackState = state
                }
            }
        }
    }
}

private struct RibbonPlayPauseButton: View {
    @Environment(\.semanticColors) private var colors

    let title: String
    let isPlaying: Bool
    let onPlayPause: () -> Void

    var body: some View {
        Button(action: onPlayPause) {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(colors.bg)
                .frame(width: 38, height: 38)
                .background(colors.accent, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying ? "Pause \(title)" : "Play \(title)")
    }
}

private struct RibbonPlayheadLeaf: View {
    @Environment(\.semanticColors) private var colors

    let peaks: [Float]
    let progress: Float
    let positionLabel: String
    let onSeek: (Float) -> Void

    var body: some View {
        HStack(spacing: Spacing.sm) {
            SeekableWaveform(
                peaks: peaks,
                progress: progress,
                onSeek: onSeek,
                active: true,
                showPlayhead: false,
                height: 32
            )
            .frame(maxWidth: .infinity)

            Text(positionLabel)
                .font(SongPadFonts.tabularLabel(size: 12, weight: .medium, relativeTo: .caption))
                .foregroundStyle(colors.text.opacity(0.72))
                .lineLimit(1)
        }
    }
}

private struct RibbonPianoNotesButton: View {
    @Environment(\.semanticColors) private var colors

    let isOpen: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            Image(systemName: "pianokeys")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isOpen ? colors.onAccent : colors.accent700)
                .frame(width: 32, height: 32)
                .background(isOpen ? colors.accent : colors.accent100, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isOpen ? "Hide played piano notes" : "Show played piano notes")
    }
}
