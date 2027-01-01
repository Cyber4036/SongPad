import SongPadModel
import SongPadUI
import SwiftUI

public typealias PianoNotesInspector = PianoPlaybackDock

private let blackPitchClasses: Set<Int> = [1, 3, 6, 8, 10]
private func isBlackKey(_ midi: Int) -> Bool {
    blackPitchClasses.contains(((midi % 12) + 12) % 12)
}

private let ivoryKeyFill = Color(red: 0xF4 / 255.0, green: 0xF1 / 255.0, blue: 0xEC / 255.0)
private let ivoryKeyLabel = Color(red: 0x20 / 255.0, green: 0x1E / 255.0, blue: 0x1D / 255.0).opacity(0.56)
private let ivoryKeyBorder = Color.black.opacity(0.16)
private let ebonyKeyFill = Color(red: 0x20 / 255.0, green: 0x1E / 255.0, blue: 0x1D / 255.0)
private let darkSageHarmony = Color(red: 0x84 / 255.0, green: 0x96 / 255.0, blue: 0x6A / 255.0)

/// Pure helper computing the collapsed chord/notes badge label.
public func collapsedPianoPillLabel(
    timeline: PianoNoteTimeline,
    positionMs: Int64,
    readout: ActivePianoReadout
) -> String {
    var seen = Set<String>()
    let activeNotes = (readout.melodyNotes + readout.harmonyNotes).filter { seen.insert($0).inserted }
    if let liveChord = readout.chordLabel, !activeNotes.isEmpty {
        return "\(liveChord) · \(activeNotes.prefix(4).joined(separator: " "))"
    }
    if !activeNotes.isEmpty {
        return activeNotes.prefix(4).joined(separator: " · ")
    }
    if let liveChord = readout.chordLabel {
        return liveChord
    }

    let cluster = timeline.clusters.last(where: { $0.startMs <= positionMs }) ?? timeline.clusters.first
    if let cluster {
        var clusterSeen = Set<String>()
        let notes = cluster.notes.map(\.label).filter { clusterSeen.insert($0).inserted }.prefix(4).joined(separator: " ")
        if let chord = cluster.chordName, !notes.isEmpty {
            return "\(chord) · \(notes)"
        } else if let chord = cluster.chordName {
            return chord
        } else if !notes.isEmpty {
            return notes
        } else {
            return "Piano"
        }
    }

    let fallbackNote = timeline.notes.last(where: { $0.startMs <= positionMs })?.label ?? timeline.notes.first?.label
    return fallbackNote ?? "Piano"
}

/// Collapsible bottom Piano Playback Dock / Notes Inspector with live chord readout,
/// 2-octave ivory/ebony keyboard, tap-to-audition, `+ Save to Notes`, and integrated waveform scrubber.
public struct PianoPlaybackDock: View {
    @Environment(\.semanticColors) private var colors
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private let title: String
    private let timeline: PianoNoteTimeline
    private let isPlaying: Bool
    private let positionMs: Int64
    private let durationMs: Int64
    private let progress: Float
    private let peaks: [Float]
    private let onPlayPause: () -> Void
    private let onSeek: (Float) -> Void
    private let onDismiss: () -> Void
    private let onSaveToNotes: (() -> Void)?
    private let saveToNotesFeedback: String
    private let onAuditionNote: ((Int) -> Void)?
    private let onStopAudition: (() -> Void)?

    @State private var isMinimized = true
    @State private var auditionMidi: Int?
    @State private var justSaved = false

    public init(
        title: String,
        timeline: PianoNoteTimeline,
        isPlaying: Bool,
        positionMs: Int64,
        durationMs: Int64,
        progress: Float,
        peaks: [Float],
        onPlayPause: @escaping () -> Void,
        onSeek: @escaping (Float) -> Void,
        onDismiss: @escaping () -> Void,
        onSaveToNotes: (() -> Void)? = nil,
        saveToNotesFeedback: String = "Saved ✓",
        onAuditionNote: ((Int) -> Void)? = nil,
        onStopAudition: (() -> Void)? = nil
    ) {
        self.title = title
        self.timeline = timeline
        self.isPlaying = isPlaying
        self.positionMs = positionMs
        self.durationMs = durationMs
        self.progress = progress
        self.peaks = peaks
        self.onPlayPause = onPlayPause
        self.onSeek = onSeek
        self.onDismiss = onDismiss
        self.onSaveToNotes = onSaveToNotes
        self.saveToNotesFeedback = saveToNotesFeedback
        self.onAuditionNote = onAuditionNote
        self.onStopAudition = onStopAudition
    }

    private var isCompactLandscape: Bool {
        verticalSizeClass == .compact
    }

    private var harmonyColor: Color {
        // Lift SongPadDark deep olive accent2 so lit harmony keys remain crisp on dark surfaces.
        if colors.isDark && colors.raw.accent2.relativeLuminance < 0.15 {
            return darkSageHarmony
        }
        return colors.accent2
    }

    private var activeRoles: [Int: PianoNoteRole] {
        var roles = timeline.activeNoteRolesAt(positionMs: positionMs)
        if let auditionMidi {
            roles[auditionMidi] = .melody
        }
        return roles
    }

    private var readout: ActivePianoReadout {
        let base = timeline.activeReadoutAt(positionMs: positionMs)
        guard let auditionMidi else { return base }
        let label = PianoNoteAnalyzer.noteLabel(auditionMidi)
        var melody = base.melodyNotes
        if !melody.contains(label) {
            melody.append(label)
        }
        return ActivePianoReadout(chordLabel: base.chordLabel, melodyNotes: melody, harmonyNotes: base.harmonyNotes)
    }

    private var collapsedPillLabel: String {
        collapsedPianoPillLabel(timeline: timeline, positionMs: positionMs, readout: readout)
    }

    private var positionLabel: String {
        "\(DurationFormat.mmss(positionMs)) / \(DurationFormat.mmss(durationMs))"
    }

    public var body: some View {
        let cornerRadius: CGFloat = isMinimized ? 26 : 20
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        VStack(spacing: 0) {
            if isCompactLandscape && isMinimized {
                CompactLandscapeDockRow(
                    title: title,
                    pillLabel: collapsedPillLabel,
                    isPlaying: isPlaying,
                    progress: progress,
                    positionLabel: positionLabel,
                    peaks: peaks,
                    onPlayPause: onPlayPause,
                    onSeek: onSeek,
                    onExpand: { isMinimized = false },
                    onDismiss: {
                        onStopAudition?()
                        onDismiss()
                    }
                )
            } else {
                if isMinimized {
                    MinimizedDockHeader(
                        title: title,
                        pillLabel: collapsedPillLabel,
                        onExpand: { isMinimized = false }
                    )
                } else {
                    ExpandedPianoInspectorContent(
                        title: title,
                        timeline: timeline,
                        readout: readout,
                        activeRoles: activeRoles,
                        harmonyColor: harmonyColor,
                        keyboardHeight: isCompactLandscape ? 66 : 88,
                        justSaved: justSaved,
                        saveToNotesFeedback: saveToNotesFeedback,
                        onSaveToNotes: onSaveToNotes.map { action in
                            {
                                action()
                                justSaved = true
                            }
                        },
                        onMinimize: {
                            isMinimized = true
                            onStopAudition?()
                        },
                        onKeyTap: { midi in
                            auditionMidi = midi
                            onAuditionNote?(midi)
                        }
                    )
                }

                DockTransportBar(
                    title: title,
                    isPlaying: isPlaying,
                    progress: progress,
                    positionLabel: positionLabel,
                    peaks: peaks,
                    onPlayPause: onPlayPause,
                    onSeek: onSeek,
                    onDismiss: {
                        onStopAudition?()
                        onDismiss()
                    }
                )
            }
        }
        .foregroundStyle(colors.text)
        .background(colors.glassFill, in: shape)
        .overlay {
            shape.strokeBorder(colors.glassStroke, lineWidth: 1)
        }
        .shadow(
            color: colors.text.opacity(colors.isDark ? 0.30 : 0.12),
            radius: 10,
            x: 0,
            y: 4
        )
        .padding(.horizontal, isCompactLandscape ? 12 : 14)
        .padding(.vertical, isCompactLandscape ? 6 : 10)
        .animation(.easeInOut(duration: 0.16), value: isMinimized)
        .task(id: auditionMidi) {
            guard let tapped = auditionMidi else { return }
            try? await Task.sleep(nanoseconds: 260_000_000)
            if auditionMidi == tapped {
                auditionMidi = nil
            }
        }
        .task(id: justSaved) {
            guard justSaved else { return }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            justSaved = false
        }
    }
}

/// Wrapper isolating `PlaybackController.stateStream` ticks inside a leaf view so parent lists
/// do not re-evaluate on every 100 ms playback tick.
public struct ObservedPianoPlaybackDock: View {
    private let controller: any PlaybackController
    private let takeId: String
    private let title: String
    private let timeline: PianoNoteTimeline
    private let peaks: [Float]
    private let fallbackDurationMs: Int64
    private let onPlayPause: () -> Void
    private let onDismiss: () -> Void
    private let onSaveToNotes: (() -> Void)?
    private let saveToNotesFeedback: String
    private let onAuditionNote: ((Int) -> Void)?
    private let onStopAudition: (() -> Void)?

    @State private var playbackState: PlaybackState

    public init(
        controller: any PlaybackController,
        takeId: String,
        title: String,
        timeline: PianoNoteTimeline,
        peaks: [Float],
        fallbackDurationMs: Int64,
        onPlayPause: @escaping () -> Void,
        onDismiss: @escaping () -> Void,
        onSaveToNotes: (() -> Void)? = nil,
        saveToNotesFeedback: String = "Saved ✓",
        onAuditionNote: ((Int) -> Void)? = nil,
        onStopAudition: (() -> Void)? = nil
    ) {
        self.controller = controller
        self.takeId = takeId
        self.title = title
        self.timeline = timeline
        self.peaks = peaks
        self.fallbackDurationMs = fallbackDurationMs
        self.onPlayPause = onPlayPause
        self.onDismiss = onDismiss
        self.onSaveToNotes = onSaveToNotes
        self.saveToNotesFeedback = saveToNotesFeedback
        self.onAuditionNote = onAuditionNote
        self.onStopAudition = onStopAudition
        self._playbackState = State(initialValue: controller.currentState)
    }

    private var metrics: (isPlaying: Bool, positionMs: Int64, durationMs: Int64, progress: Float) {
        switch playbackState {
        case .playing(let source, let pos, let dur) where source.takeId == takeId:
            let safeDur = max(dur, fallbackDurationMs)
            let p = safeDur > 0 ? Float(pos) / Float(safeDur) : 0
            return (true, pos, safeDur, min(max(p, 0), 1))
        case .paused(let source, let pos, let dur) where source.takeId == takeId:
            let safeDur = max(dur, fallbackDurationMs)
            let p = safeDur > 0 ? Float(pos) / Float(safeDur) : 0
            return (false, pos, safeDur, min(max(p, 0), 1))
        case .ended(let source, let dur) where source.takeId == takeId:
            let safeDur = max(dur, fallbackDurationMs)
            return (false, safeDur, safeDur, 1)
        default:
            return (false, 0, fallbackDurationMs, 0)
        }
    }

    public var body: some View {
        let current = metrics
        PianoPlaybackDock(
            title: title,
            timeline: timeline,
            isPlaying: current.isPlaying,
            positionMs: current.positionMs,
            durationMs: current.durationMs,
            progress: current.progress,
            peaks: peaks,
            onPlayPause: onPlayPause,
            onSeek: { fraction in
                let target = Int64((Float(max(0, current.durationMs)) * min(max(fraction, 0), 1)).rounded())
                controller.seekTo(positionMs: target)
            },
            onDismiss: onDismiss,
            onSaveToNotes: onSaveToNotes,
            saveToNotesFeedback: saveToNotesFeedback,
            onAuditionNote: onAuditionNote,
            onStopAudition: onStopAudition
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

private struct CompactLandscapeDockRow: View {
    @Environment(\.semanticColors) private var colors

    let title: String
    let pillLabel: String
    let isPlaying: Bool
    let progress: Float
    let positionLabel: String
    let peaks: [Float]
    let onPlayPause: () -> Void
    let onSeek: (Float) -> Void
    let onExpand: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onPlayPause) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(colors.bg)
                    .frame(width: 34, height: 34)
                    .background(colors.accent, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPlaying ? "Pause \(title)" : "Play \(title)")

            Text(title)
                .font(SongPadFonts.body(size: 12, weight: .semibold, relativeTo: .caption))
                .foregroundStyle(colors.text)
                .lineLimit(1)
                .frame(maxWidth: 112, alignment: .leading)

            SeekableWaveform(
                peaks: peaks,
                progress: progress,
                onSeek: onSeek,
                active: true,
                showPlayhead: true,
                height: 28
            )
            .frame(maxWidth: .infinity)

            Text(positionLabel)
                .font(SongPadFonts.tabularLabel(size: 11.5, weight: .medium, relativeTo: .caption2))
                .foregroundStyle(colors.text.opacity(0.72))
                .lineLimit(1)

            ExpandPianoPill(label: pillLabel, maxWidth: 140, action: onExpand)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(colors.text.opacity(0.55))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close player")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
    }
}

private struct MinimizedDockHeader: View {
    @Environment(\.semanticColors) private var colors

    let title: String
    let pillLabel: String
    let onExpand: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(SongPadFonts.body(size: 12, weight: .medium, relativeTo: .caption))
                .foregroundStyle(colors.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)

            ExpandPianoPill(label: pillLabel, maxWidth: 220, action: onExpand)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 2)
    }
}

private struct ExpandPianoPill: View {
    @Environment(\.semanticColors) private var colors

    let label: String
    let maxWidth: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(label)
                    .font(SongPadFonts.body(size: 12, weight: .semibold, relativeTo: .caption))
                    .foregroundStyle(colors.accent800)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.up")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(colors.accent800)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .frame(maxWidth: maxWidth)
            .background(colors.accent100, in: Capsule())
            .overlay {
                Capsule().strokeBorder(colors.accent.opacity(0.40), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Expand piano view, \(label)")
    }
}

private struct ExpandedPianoInspectorContent: View {
    @Environment(\.semanticColors) private var colors

    let title: String
    let timeline: PianoNoteTimeline
    let readout: ActivePianoReadout
    let activeRoles: [Int: PianoNoteRole]
    let harmonyColor: Color
    let keyboardHeight: CGFloat
    let justSaved: Bool
    let saveToNotesFeedback: String
    let onSaveToNotes: (() -> Void)?
    let onMinimize: () -> Void
    let onKeyTap: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                LiveChordAndNotesReadout(
                    readout: readout,
                    fallbackChord: timeline.phrases.first?.chordName,
                    fallbackTitle: title,
                    hasNotes: timeline.isNotEmpty,
                    harmonyColor: harmonyColor
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 6) {
                    if let onSaveToNotes, timeline.isNotEmpty {
                        Button(action: onSaveToNotes) {
                            Text(justSaved ? saveToNotesFeedback : "+ Save to Notes")
                                .font(SongPadFonts.body(size: 11, weight: .semibold, relativeTo: .caption2))
                                .foregroundStyle(colors.accent2_800)
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(colors.accent2_100, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Button(action: onMinimize) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(colors.text)
                            .frame(width: 28, height: 28)
                            .background(colors.bg, in: Circle())
                            .overlay {
                                Circle().strokeBorder(colors.divider, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Minimize piano view")
                }
            }

            LivePlaybackKeyboard(
                minNote: timeline.minKeyboardNote,
                maxNote: timeline.maxKeyboardNote,
                activeRoles: activeRoles,
                harmonyColor: harmonyColor,
                keyboardHeight: keyboardHeight,
                onKeyTap: onKeyTap
            )

            HStack {
                HStack(spacing: 12) {
                    LegendDot(color: colors.accent, label: "Melody")
                    LegendDot(color: harmonyColor, label: "Harmony")
                }
                Spacer()
                Text("\(timeline.notes.count) notes · Tap key to audition")
                    .font(SongPadFonts.body(size: 10.5, relativeTo: .caption2))
                    .foregroundStyle(colors.text.opacity(0.65))
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }
}

private struct LiveChordAndNotesReadout: View {
    @Environment(\.semanticColors) private var colors

    let readout: ActivePianoReadout
    let fallbackChord: String?
    let fallbackTitle: String
    let hasNotes: Bool
    let harmonyColor: Color

    var body: some View {
        if !hasNotes && !readout.hasActiveNotes {
            Text(fallbackTitle)
                .font(SongPadFonts.body(size: 12.5, weight: .semibold, relativeTo: .caption))
                .foregroundStyle(colors.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
        } else {
            let badgeText = readout.chordLabel ?? fallbackChord
            let melodyText = readout.melodyNotes.isEmpty ? "—" : readout.melodyNotes.joined(separator: " · ")
            let harmonyText = readout.harmonyNotes.joined(separator: " ")

            HStack(spacing: 7) {
                if let badgeText {
                    Text(badgeText)
                        .font(SongPadFonts.heading(size: 13, relativeTo: .caption))
                        .foregroundStyle(colors.accent800)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(colors.accent100, in: Capsule())
                }

                HStack(spacing: 5) {
                    Text(melodyText)
                        .font(SongPadFonts.body(size: 12.5, weight: .semibold, relativeTo: .caption))
                        .foregroundStyle(colors.accent)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if !harmonyText.isEmpty {
                        Text("|")
                            .font(SongPadFonts.body(size: 12, relativeTo: .caption))
                            .foregroundStyle(colors.text.opacity(0.35))
                        Text(harmonyText)
                            .font(SongPadFonts.body(size: 12, weight: .semibold, relativeTo: .caption))
                            .foregroundStyle(harmonyColor)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
        }
    }
}

private struct LegendDot: View {
    @Environment(\.semanticColors) private var colors

    let color: Color
    let label: String

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(label)
                .font(SongPadFonts.body(size: 10.5, relativeTo: .caption2))
                .foregroundStyle(colors.text.opacity(0.72))
        }
    }
}

private struct DockTransportBar: View {
    @Environment(\.semanticColors) private var colors

    let title: String
    let isPlaying: Bool
    let progress: Float
    let positionLabel: String
    let peaks: [Float]
    let onPlayPause: () -> Void
    let onSeek: (Float) -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onPlayPause) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(colors.bg)
                    .frame(width: 38, height: 38)
                    .background(colors.accent, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPlaying ? "Pause \(title)" : "Play \(title)")

            SeekableWaveform(
                peaks: peaks,
                progress: progress,
                onSeek: onSeek,
                active: true,
                showPlayhead: true,
                height: 34
            )
            .frame(maxWidth: .infinity)

            Text(positionLabel)
                .font(SongPadFonts.tabularLabel(size: 12, weight: .medium, relativeTo: .caption))
                .foregroundStyle(colors.text.opacity(0.72))
                .lineLimit(1)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(colors.text.opacity(0.55))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close player")
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }
}

private struct LivePlaybackKeyboard: View {
    @Environment(\.semanticColors) private var colors

    let minNote: Int
    let maxNote: Int
    let activeRoles: [Int: PianoNoteRole]
    let harmonyColor: Color
    let keyboardHeight: CGFloat
    let onKeyTap: (Int) -> Void

    private var startNote: Int {
        isBlackKey(minNote) ? max(21, minNote - 1) : minNote
    }

    private var endNote: Int {
        isBlackKey(maxNote) ? min(108, maxNote + 1) : maxNote
    }

    private var whiteNotes: [Int] {
        (startNote...endNote).filter { !isBlackKey($0) }
    }

    private var blackNotes: [Int] {
        (startNote...endNote).filter { isBlackKey($0) }
    }

    var body: some View {
        let whites = whiteNotes
        let blacks = blackNotes
        let whiteIndexByMidi = Dictionary(uniqueKeysWithValues: whites.enumerated().map { ($0.element, $0.offset) })
        let blackHeight = keyboardHeight * 0.59
        let needsScroll = whites.count > 14

        GeometryReader { proxy in
            let visibleWhites = max(1, min(whites.count, 14))
            let whiteWidth = proxy.size.width / CGFloat(visibleWhites)
            let totalWidth = whiteWidth * CGFloat(whites.count)
            let blackWidth = whiteWidth * 0.62

            let content = ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(whites, id: \.self) { midi in
                        WhiteKeyView(
                            midi: midi,
                            role: activeRoles[midi],
                            accentColor: colors.accent,
                            harmonyColor: harmonyColor,
                            litLabelColor: colors.bg,
                            width: whiteWidth,
                            height: keyboardHeight,
                            onTap: { onKeyTap(midi) }
                        )
                    }
                }

                ForEach(blacks, id: \.self) { midi in
                    if let leftWhiteIdx = whiteIndexByMidi[midi - 1] {
                        let xOffset = whiteWidth * (CGFloat(leftWhiteIdx) + 0.68)
                        BlackKeyView(
                            midi: midi,
                            role: activeRoles[midi],
                            accentColor: colors.accent,
                            harmonyColor: harmonyColor,
                            litLabelColor: colors.bg,
                            width: blackWidth,
                            height: blackHeight,
                            onTap: { onKeyTap(midi) }
                        )
                        .offset(x: xOffset, y: activeRoles[midi] != nil ? 2 : 0)
                    }
                }
            }
            .frame(width: needsScroll ? totalWidth : proxy.size.width, height: keyboardHeight, alignment: .topLeading)

            if needsScroll {
                ScrollView(.horizontal, showsIndicators: false) {
                    content
                }
            } else {
                content
            }
        }
        .frame(height: keyboardHeight)
        .background(ebonyKeyFill)
        .compositingGroup()
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(colors.divider, lineWidth: 1)
        }
    }
}

private struct WhiteKeyView: View {
    let midi: Int
    let role: PianoNoteRole?
    let accentColor: Color
    let harmonyColor: Color
    let litLabelColor: Color
    let width: CGFloat
    let height: CGFloat
    let onTap: () -> Void

    var body: some View {
        let isLit = role != nil
        let keyFill: Color = {
            switch role {
            case .melody: return accentColor
            case .harmony: return harmonyColor
            case nil: return ivoryKeyFill
            }
        }()
        let label = PianoNoteAnalyzer.noteLabel(midi)
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 2,
            bottomLeadingRadius: 8,
            bottomTrailingRadius: 8,
            topTrailingRadius: 2,
            style: .continuous
        )

        Button(action: onTap) {
            VStack(spacing: 2) {
                Spacer(minLength: 0)
                if isLit {
                    Circle()
                        .fill(litLabelColor)
                        .frame(width: 5.5, height: 5.5)
                }
                Text(label)
                    .font(SongPadFonts.body(size: 8.5, weight: .bold, relativeTo: .caption2))
                    .foregroundStyle(isLit ? litLabelColor : ivoryKeyLabel)
                    .lineLimit(1)
            }
            .padding(.bottom, 4)
            .frame(width: width, height: height)
            .background(keyFill, in: shape)
            .overlay {
                shape.strokeBorder(ivoryKeyBorder, lineWidth: 0.6)
            }
            .offset(y: isLit ? 2 : 0)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Piano key \(label)")
    }
}

private struct BlackKeyView: View {
    let midi: Int
    let role: PianoNoteRole?
    let accentColor: Color
    let harmonyColor: Color
    let litLabelColor: Color
    let width: CGFloat
    let height: CGFloat
    let onTap: () -> Void

    var body: some View {
        let isLit = role != nil
        let keyFill: Color = {
            switch role {
            case .melody: return accentColor
            case .harmony: return harmonyColor
            case nil: return ebonyKeyFill
            }
        }()
        let pitchLabel = PianoNoteAnalyzer.pitchClassName(midi)
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 2,
            bottomLeadingRadius: 6,
            bottomTrailingRadius: 6,
            topTrailingRadius: 2,
            style: .continuous
        )

        Button(action: onTap) {
            ZStack(alignment: .bottom) {
                shape
                    .fill(keyFill)
                    .shadow(color: .black.opacity(0.30), radius: isLit ? 2 : 3, x: 0, y: 2)
                if isLit {
                    Text(pitchLabel)
                        .font(SongPadFonts.body(size: 7.5, weight: .bold, relativeTo: .caption2))
                        .foregroundStyle(litLabelColor)
                        .lineLimit(1)
                        .padding(.bottom, 4)
                }
            }
            .frame(width: width, height: height)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Piano key \(PianoNoteAnalyzer.noteLabel(midi))")
    }
}

private extension RGBA {
    var relativeLuminance: Double {
        func linearize(_ channel: Double) -> Double {
            channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }
}
