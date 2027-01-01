import SongPadModel
import SongPadUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Recording screen with independent Voice, Piano, and Lyrics layer toggles,
/// live 10 Hz waveform, review-before-save scrubbing, docked multi-touch piano,
/// collapsible live lyrics, and save-to-song / new-song / take-name sheet.
public struct RecordScreen: View {
    @Environment(\.semanticColors) private var colors
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @Bindable private var store: CaptureStore
    private let songId: String?
    private let initialType: TakeType
    private let autoStart: Bool
    private let openLyrics: Bool
    private let onNavigateToSong: (String) -> Void
    private let onClose: () -> Void

    @State private var lyricsLayer = false
    @State private var lyricsCollapsed = false
    @State private var initialLyricsApplied = false
    @State private var octaveShift = 0
    @State private var keySize: PianoKeySize = .medium
    @State private var showingSaveSheet = false
    @State private var showDiscardConfirmation = false
    @State private var discardConfirmed = false
    @State private var isKeyboardVisible = false
    @State private var transientMessage: String?

    public init(
        store: CaptureStore,
        songId: String? = nil,
        initialType: TakeType = .voice,
        autoStart: Bool = false,
        openLyrics: Bool = false,
        onNavigateToSong: @escaping (String) -> Void = { _ in },
        onClose: @escaping () -> Void = {}
    ) {
        self.store = store
        self.songId = songId
        self.initialType = initialType
        self.autoStart = autoStart
        self.openLyrics = openLyrics
        self.onNavigateToSong = onNavigateToSong
        self.onClose = onClose
    }

    private var resolvedTitle: String {
        if let name = store.activeSongName, !name.isEmpty {
            return name
        }
        if lyricsLayer, let lyricName = store.activeLyrics?.name, !lyricName.isEmpty {
            return lyricName
        }
        return store.boundSongId != nil ? "Song take" : "Loose idea"
    }

    private var isCompactHeight: Bool {
        verticalSizeClass == .compact
    }

    public var body: some View {
        let currentState = store.discreteState
        let voiceActive = currentState.type == .voice || currentState.type == .voicePiano
        let pianoActive = currentState.type == .piano || currentState.type == .voicePiano
        let compactForLyricsKeyboard = isKeyboardVisible && lyricsLayer
        let headerCompact = isCompactHeight || compactForLyricsKeyboard
        let showPiano = !isKeyboardVisible && pianoActive && isPianoVisibleState(currentState)
        let showTransport = !(compactForLyricsKeyboard && isIdleTransportState(currentState))

        VStack(spacing: 0) {
            RecordTopBar(
                voiceActive: voiceActive,
                pianoActive: pianoActive,
                lyricsActive: lyricsLayer,
                compact: headerCompact,
                onClose: handleCloseTap,
                onToggleVoice: { toggleVoice(currentType: currentState.type) },
                onTogglePiano: { togglePiano(currentType: currentState.type) },
                onToggleLyrics: toggleLyrics
            )

            RecordContextHeader(
                store: store,
                state: currentState,
                title: resolvedTitle,
                lyricsLayer: lyricsLayer,
                hasNonEmptyLyrics: store.activeLyrics?.hasNonEmptyText == true,
                compact: headerCompact,
                onDoneLyrics: handleCloseTap
            )

            if let transientMessage {
                InlineDisclosure(
                    text: transientMessage,
                    onDismiss: { self.transientMessage = nil }
                )
                .padding(.horizontal, Spacing.screen)
                .padding(.top, 4)
            }

            RecordStageView(
                store: store,
                state: currentState,
                lyricsLayer: lyricsLayer,
                activeLyrics: store.activeLyrics,
                isCollapsedLyrics: $lyricsCollapsed,
                compactWaveform: pianoActive || isCompactHeight,
                onScrub: { store.dispatch(.scrub($0)) },
                onRetryReset: { store.dispatch(.reset) },
                onPermissionAction: { store.dispatch(.start) },
                onEditLyricsSection: { sectionId, text in
                    store.editLyricsSection(sectionId: sectionId, text: text)
                },
                onInsertLyricsSection: { tag, custom in
                    Task { await store.insertLyricsSection(tag: tag, customLabel: custom) }
                },
                onRetagLyricsSection: { sectionId, tag, custom in
                    Task { await store.retagLyricsSection(sectionId: sectionId, tag: tag, customLabel: custom) }
                },
                onDeleteLyricsSection: { sectionId in
                    Task { await store.deleteLyricsSection(sectionId: sectionId) }
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if showPiano {
                DockedPianoPanel(
                    keySize: $keySize,
                    octaveShift: $octaveShift,
                    octaves: isCompactHeight ? 3 : 2,
                    keyHeight: isCompactHeight ? 116 : 148,
                    fillWidth: isCompactHeight,
                    onKeyDown: { note, velocity, nanos in
                        store.dispatch(.keyDown(note: note, velocity: velocity, eventTimeNanos: nanos))
                    },
                    onKeyUp: { note, nanos in
                        store.dispatch(.keyUp(note: note, eventTimeNanos: nanos))
                    }
                )
            }

            if showTransport {
                RecordTransportBar(
                    store: store,
                    state: currentState,
                    compact: isCompactHeight,
                    onStart: { store.dispatch(.start) },
                    onPause: { store.dispatch(.pause) },
                    onResume: { store.dispatch(.resume) },
                    onPlayReview: { store.dispatch(.playReview) },
                    onPauseReview: { store.dispatch(.pauseReview) },
                    onScrub: { store.dispatch(.scrub($0)) },
                    onRequestDiscard: { store.dispatch(.requestDiscard) },
                    onRequestSave: { showingSaveSheet = true }
                )
            }
        }
        .background(colors.bg.ignoresSafeArea())
        .navigationTitle(resolvedTitle)
        .navigationBarBackButtonHidden(true)
        .applyHiddenNavigationTitle()
        .modifier(RecordKeyboardVisibilityObserver(isKeyboardVisible: $isKeyboardVisible))
        .task(id: "\(songId ?? "")-\(initialType.rawValue)-\(autoStart)") {
            let effectsStream = store.effectsStream
            let effectsTask = Task { @MainActor in
                for await effect in effectsStream {
                    guard !Task.isCancelled else { break }
                    handleEffect(effect)
                }
            }
            defer { effectsTask.cancel() }

            store.bind(songId: songId, initialType: initialType, autoStart: autoStart)
            store.refreshMicrophonePermission()
            if openLyrics && !initialLyricsApplied {
                initialLyricsApplied = true
                lyricsLayer = true
                if store.boundSongId == nil {
                    await store.ensureStandaloneLyricsForCapture()
                }
            }

            await effectsTask.value
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                if case .permissionDenied = store.state {
                    store.refreshMicrophonePermission()
                }
            case .inactive, .background:
                Task { await store.flushLyricsDrafts() }
            @unknown default:
                break
            }
        }
        .onChange(of: store.discreteState.confirmDiscard) { _, shouldConfirm in
            if shouldConfirm {
                discardConfirmed = false
            }
            if showDiscardConfirmation != shouldConfirm {
                showDiscardConfirmation = shouldConfirm
            }
        }
        .onChange(of: showDiscardConfirmation) { _, isPresented in
            if !isPresented {
                let wasConfirmed = discardConfirmed
                discardConfirmed = false
                if !wasConfirmed && store.discreteState.confirmDiscard {
                    store.dispatch(.cancelDiscard)
                }
            }
        }
        .confirmationDialog(
            "Discard this recording?",
            isPresented: $showDiscardConfirmation,
            titleVisibility: .visible
        ) {
            Button("Discard", role: .destructive) {
                discardConfirmed = true
                store.dispatch(.confirmDiscard)
            }
            Button("Keep recording", role: .cancel) {
                // External and button-based dismissals both route through `onChange(of: showDiscardConfirmation)`.
            }
        } message: {
            Text("The audio you just recorded will be deleted. This can't be undone.")
        }
        .sheet(isPresented: $showingSaveSheet) {
            SaveTakeSheet(
                takeType: currentState.type,
                boundSongId: store.boundSongId,
                boundSongName: store.activeSongName,
                availableSongs: store.availableSongs,
                onSave: { takeName, selectedSongId, newSongName in
                    showingSaveSheet = false
                    Task {
                        if selectedSongId != store.boundSongId {
                            await store.selectSongForCapture(selectedSongId)
                        }
                        store.dispatch(.save(takeName: takeName, newSongName: newSongName))
                    }
                }
            )
            .presentationDetents([.medium, .large])
        }
    }

    private func handleEffect(_ effect: CaptureEffect) {
        switch effect {
        case .navigateToSong(let targetSongId):
            onNavigateToSong(targetSongId)
        case .finished:
            onClose()
        case .requestMicrophonePermission:
            Task { await store.requestMicrophonePermissionIfNeeded() }
        case .openAppSettings:
            store.openAppSettings()
        case .message(let text):
            transientMessage = text
        }
    }

    private func handleCloseTap() {
        switch store.state {
        case .saving:
            return
        case .failed:
            store.dispatch(.reset)
            Task {
                await store.finishStandaloneLyricsSession()
                onClose()
            }
        default:
            if store.state.holdsOpenTake {
                store.dispatch(.requestDiscard)
            } else {
                Task {
                    await store.finishStandaloneLyricsSession()
                    onClose()
                }
            }
        }
    }

    private func toggleVoice(currentType: TakeType) {
        let nextType: TakeType
        switch currentType {
        case .voice: nextType = .piano
        case .piano: nextType = .voicePiano
        case .voicePiano: nextType = .piano
        }
        store.dispatch(.selectType(nextType))
    }

    private func togglePiano(currentType: TakeType) {
        let nextType: TakeType
        switch currentType {
        case .voice: nextType = .voicePiano
        case .piano: nextType = .voice
        case .voicePiano: nextType = .voice
        }
        store.dispatch(.selectType(nextType))
    }

    private func toggleLyrics() {
        if lyricsLayer {
            lyricsLayer = false
        } else {
            lyricsLayer = true
            lyricsCollapsed = false
            Task {
                if store.boundSongId == nil && store.activeLyrics == nil {
                    await store.ensureStandaloneLyricsForCapture()
                } else if store.activeLyrics == nil || store.activeLyrics?.sections.isEmpty == true {
                    await store.insertLyricsSection(tag: .verse, customLabel: nil)
                }
            }
        }
    }

    private func isPianoVisibleState(_ state: CaptureState) -> Bool {
        switch state {
        case .ready, .recording, .paused, .reviewing:
            return true
        default:
            return false
        }
    }

    private func isIdleTransportState(_ state: CaptureState) -> Bool {
        switch state {
        case .ready, .permissionDenied:
            return true
        default:
            return false
        }
    }
}

private extension View {
    @ViewBuilder
    func applyHiddenNavigationTitle() -> some View {
        if #available(iOS 18.0, *) {
            self
                .toolbarTitleDisplayMode(.inline)
                .toolbar(removing: .title)
        } else {
            self.navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct RecordKeyboardVisibilityObserver: ViewModifier {
    @Binding var isKeyboardVisible: Bool

    func body(content: Content) -> some View {
        #if canImport(UIKit)
        content
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                if !isKeyboardVisible {
                    isKeyboardVisible = true
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                if isKeyboardVisible {
                    isKeyboardVisible = false
                }
            }
        #else
        content
        #endif
    }
}

// MARK: - Extracted Subviews

private struct RecordTopBar: View {
    let voiceActive: Bool
    let pianoActive: Bool
    let lyricsActive: Bool
    let compact: Bool
    let onClose: () -> Void
    let onToggleVoice: () -> Void
    let onTogglePiano: () -> Void
    let onToggleLyrics: () -> Void

    var body: some View {
        HStack {
            IconAction(
                systemImage: "xmark",
                accessibilityLabel: "Close",
                style: .outlined,
                action: onClose
            )

            Spacer()

            HStack(spacing: 6) {
                LayerTogglePill("Voice", active: voiceActive, action: onToggleVoice)
                LayerTogglePill("Piano", active: pianoActive, action: onTogglePiano)
                LayerTogglePill("Lyrics", active: lyricsActive, action: onToggleLyrics)
            }
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.vertical, compact ? 6 : 10)
    }
}

private struct RecordContextHeader: View {
    @Environment(\.semanticColors) private var colors

    let store: CaptureStore
    let state: CaptureState
    let title: String
    let lyricsLayer: Bool
    let hasNonEmptyLyrics: Bool
    let compact: Bool
    let onDoneLyrics: () -> Void

    private var isRecording: Bool {
        if case .recording = state { return true }
        return false
    }

    private var kickerText: String {
        switch state {
        case .recording:
            return "RECORDING"
        case .paused, .reviewing:
            return "PAUSED — TAP WAVEFORM TO SCRUB"
        case .interrupted:
            return "INTERRUPTED"
        default:
            return "READY WHEN YOU ARE"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !compact {
                HStack(spacing: 7) {
                    if isRecording {
                        Circle()
                            .fill(colors.record)
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                    }
                    Text(kickerText)
                        .font(SongPadFonts.body(size: 11, weight: .bold, relativeTo: .caption2))
                        .tracking(1.1)
                        .foregroundStyle(isRecording ? colors.record : colors.textTertiary)
                }
            }

            HStack(spacing: 10) {
                Text(title)
                    .font(SongPadFonts.heading(size: compact ? 18 : 22, relativeTo: .title2))
                    .foregroundStyle(colors.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if lyricsLayer && state.holdsOpenTake {
                    LyricsHeaderTimerBadge(store: store, discreteState: state)
                } else if lyricsLayer, case .ready = state, hasNonEmptyLyrics {
                    PrimaryButton("Done", compact: true, action: onDoneLyrics)
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, compact ? 2 : 4)
    }
}

private struct LyricsHeaderTimerBadge: View {
    @Environment(\.semanticColors) private var colors

    let store: CaptureStore
    let discreteState: CaptureState

    private var isRecording: Bool {
        if case .recording = discreteState { return true }
        return false
    }

    private var displayedMs: Int64 {
        switch discreteState {
        case .recording:
            return store.liveElapsedMs
        case .paused(_, let elapsed, _, _):
            let pos = store.liveReview.positionMs
            return pos > 0 ? pos : elapsed
        case .reviewing:
            return store.liveReview.positionMs
        default:
            return 0
        }
    }

    var body: some View {
        Text(DurationFormat.mmss(displayedMs))
            .font(SongPadFonts.tabularLabel(size: 14, weight: .semibold, relativeTo: .callout))
            .foregroundStyle(isRecording ? colors.record : colors.text)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(isRecording ? colors.record.opacity(0.14) : colors.surface, in: Capsule())
            .overlay {
                Capsule().strokeBorder(isRecording ? colors.record.opacity(0.4) : colors.divider, lineWidth: 1)
            }
    }
}

private struct RecordStageView: View {
    @Environment(\.semanticColors) private var colors

    let store: CaptureStore
    let state: CaptureState
    let lyricsLayer: Bool
    let activeLyrics: LyricsDocument?
    @Binding var isCollapsedLyrics: Bool
    let compactWaveform: Bool
    let onScrub: (Float) -> Void
    let onRetryReset: () -> Void
    let onPermissionAction: () -> Void
    let onEditLyricsSection: (String, String) -> Void
    let onInsertLyricsSection: (SectionTag, String?) -> Void
    let onRetagLyricsSection: (String, SectionTag, String?) -> Void
    let onDeleteLyricsSection: (String) -> Void

    var body: some View {
        switch state {
        case .saving:
            VStack(spacing: Spacing.sm) {
                ProgressView()
                    .tint(colors.accent)
                Text("Saving…")
                    .font(SongPadFonts.titleMedium)
                    .foregroundStyle(colors.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .saved:
            Text("Saved")
                .font(SongPadFonts.titleMedium)
                .foregroundStyle(colors.success)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .discarded:
            EmptyState(
                systemImage: "mic",
                title: "Recording discarded",
                body: "Nothing was kept.",
                actionLabel: "Record again",
                onAction: onRetryReset
            )

        case .failed(let error, _, _):
            EmptyState(
                systemImage: "mic.slash",
                title: "Recording failed",
                body: error.message,
                actionLabel: "Try again",
                onAction: onRetryReset
            )

        case .permissionDenied(_, _, let permanent):
            EmptyState(
                systemImage: "mic.slash",
                title: "SongPad needs the microphone",
                body: "Recording captures audio only while this screen is open. Nothing leaves your device.",
                actionLabel: permanent ? "Open settings" : "Allow microphone",
                onAction: onPermissionAction
            )

        case .lowStorage(_, _, let freeBytes):
            EmptyState(
                systemImage: "externaldrive.badge.exclamationmark",
                title: "Not enough free space",
                body: "About \(max(0, freeBytes / (1024 * 1024))) MB is free. Recording needs at least 100 MB free space to capture safely.",
                actionLabel: "Try again",
                onAction: onRetryReset
            )

        default:
            if lyricsLayer {
                LiveLyricsOverlay(
                    document: activeLyrics,
                    isCollapsed: $isCollapsedLyrics,
                    onEditSection: onEditLyricsSection,
                    onInsertSection: onInsertLyricsSection,
                    onRetagSection: onRetagLyricsSection,
                    onDeleteSection: onDeleteLyricsSection
                )
            } else {
                WaveformTimerStage(
                    store: store,
                    state: state,
                    compact: compactWaveform,
                    onScrub: onScrub
                )
            }
        }
    }
}

private struct WaveformTimerStage: View {
    @Environment(\.semanticColors) private var colors

    let store: CaptureStore
    let state: CaptureState
    let compact: Bool
    let onScrub: (Float) -> Void

    private var totalMs: Int64? {
        switch state {
        case .paused(_, let elapsed, _, _),
             .reviewing(_, let elapsed, _, _):
            return elapsed
        default:
            return nil
        }
    }

    private var isRecording: Bool {
        if case .recording = state { return true }
        return false
    }

    var body: some View {
        VStack(spacing: compact ? 8 : 14) {
            Spacer(minLength: 0)

            WaveformElapsedLabel(store: store, discreteState: state, compact: compact)

            if let totalMs {
                Text("of \(DurationFormat.mmss(totalMs))")
                    .font(SongPadFonts.labelSmall)
                    .foregroundStyle(colors.textTertiary)
            }

            waveformContent

            if case .ready(let type, _, let permission, let qualityMode) = state {
                Text(readyHint(type: type, permission: permission, qualityMode: qualityMode))
                    .font(SongPadFonts.body(size: 13, relativeTo: .footnote))
                    .foregroundStyle(colors.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, compact ? 2 : 6)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var waveformContent: some View {
        let waveHeight: CGFloat = compact ? 56 : Dimens.waveformHeight
        switch state {
        case .paused, .reviewing:
            ReviewSeekableWaveformLeaf(
                store: store,
                barCount: 64,
                height: waveHeight,
                onScrub: onScrub
            )
        case .interrupted(_, let reason, _, _):
            Text(interruptionCopy(reason))
                .font(SongPadFonts.bodyMedium)
                .foregroundStyle(colors.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.vertical, 12)
        default:
            StoreLiveWaveform(
                store: store,
                isRecording: isRecording,
                streamID: state.session?.takeId ?? "idle",
                barCount: 64,
                height: waveHeight
            )
        }
    }

    private func readyHint(type: TakeType, permission: PermissionState, qualityMode: QualityMode) -> String {
        if permission != .granted {
            return "Tap Record to allow the microphone."
        }
        if type == .voicePiano {
            return "Use headphones for best Voice + Piano quality"
        }
        if qualityMode == .lossless {
            return "Lossless FLAC · tap record and play"
        }
        return "Tap record and play — name it later, or don't"
    }

    private func interruptionCopy(_ reason: InterruptionReason) -> String {
        switch reason {
        case .focusLossTransient:
            return "Recording paused — another app took the audio. Resume when you're ready."
        case .focusLossPermanent:
            return "Recording stopped — another app took over audio. Your take so far is safe."
        case .headphonesUnplugged:
            return "Recording paused — headphones were unplugged."
        case .bluetoothDisconnected:
            return "Recording paused — a Bluetooth device disconnected."
        case .lowStorage:
            return "Recording paused — the device is almost out of storage."
        }
    }
}

private struct DockedPianoPanel: View {
    @Environment(\.semanticColors) private var colors

    @Binding var keySize: PianoKeySize
    @Binding var octaveShift: Int
    let octaves: Int
    let keyHeight: CGFloat
    let fillWidth: Bool
    let onKeyDown: (Int, Int, Int64) -> Void
    let onKeyUp: (Int, Int64) -> Void

    var body: some View {
        VStack(spacing: 6) {
            Rectangle()
                .fill(colors.divider)
                .frame(height: 1)

            PianoControlsBar(
                keySize: $keySize,
                octaveShift: $octaveShift,
                octavesShown: octaves
            )

            PianoKeyboardView(
                startNote: 48 + 12 * octaveShift,
                octaves: octaves,
                keySize: keySize,
                keyHeight: keyHeight,
                fillWidth: fillWidth,
                onKeyDown: onKeyDown,
                onKeyUp: onKeyUp
            )
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(colors.surface)
    }
}

private struct WaveformElapsedLabel: View {
    @Environment(\.semanticColors) private var colors

    let store: CaptureStore
    let discreteState: CaptureState
    let compact: Bool

    private var isRecording: Bool {
        if case .recording = discreteState { return true }
        return false
    }

    private var elapsedMs: Int64 {
        switch discreteState {
        case .recording:
            return store.liveElapsedMs
        case .paused(_, let elapsed, _, _):
            let pos = store.liveReview.positionMs
            return pos > 0 ? pos : elapsed
        case .reviewing:
            return store.liveReview.positionMs
        case .interrupted(_, _, let elapsed, _):
            return elapsed
        default:
            return 0
        }
    }

    var body: some View {
        let label = DurationFormat.mmss(elapsedMs)
        Text(label)
            .font(SongPadFonts.heading(size: compact ? 40 : 52, relativeTo: .largeTitle).monospacedDigit())
            .foregroundStyle(isRecording ? colors.record : colors.text)
            .accessibilityLabel("Elapsed time \(label)")
    }
}

private struct TransportElapsedLabel: View {
    @Environment(\.semanticColors) private var colors

    let store: CaptureStore

    var body: some View {
        Text(DurationFormat.mmss(store.liveElapsedMs))
            .font(SongPadFonts.tabularLabel(size: 12, weight: .bold, relativeTo: .caption))
            .foregroundStyle(colors.text)
    }
}

private struct TransportReviewElapsedLabel: View {
    @Environment(\.semanticColors) private var colors

    let store: CaptureStore
    let fallbackMs: Int64

    var body: some View {
        let pos = store.liveReview.positionMs
        Text(DurationFormat.mmss(pos > 0 ? pos : fallbackMs))
            .font(SongPadFonts.tabularLabel(size: 12, weight: .bold, relativeTo: .caption))
            .foregroundStyle(colors.text)
    }
}

private struct ReviewSeekableWaveformLeaf: View {
    let store: CaptureStore
    let barCount: Int
    let height: CGFloat
    let onScrub: (Float) -> Void

    var body: some View {
        SeekableWaveform(
            peaks: store.reviewPeaks,
            progress: store.liveReview.progress,
            onSeek: onScrub,
            barCount: barCount,
            height: height
        )
    }
}

private struct StoreLiveWaveform: View {
    let store: CaptureStore
    let isRecording: Bool
    let streamID: String
    let barCount: Int
    let height: CGFloat

    @State private var stream: AsyncStream<Float>?
    @State private var activeStreamID: String = ""

    var body: some View {
        LiveWaveform(
            amplitudes: stream,
            isRecording: isRecording,
            streamID: activeStreamID.isEmpty ? "uninitialized" : activeStreamID,
            barCount: barCount,
            height: height
        )
        .onAppear {
            if stream == nil || activeStreamID != streamID {
                stream = store.amplitudesStream
                activeStreamID = streamID
            }
        }
        .onChange(of: streamID) { _, nextID in
            stream = store.amplitudesStream
            activeStreamID = nextID
        }
    }
}

private struct RecordTransportBar: View {
    @Environment(\.semanticColors) private var colors

    let store: CaptureStore
    let state: CaptureState
    let compact: Bool
    let onStart: () -> Void
    let onPause: () -> Void
    let onResume: () -> Void
    let onPlayReview: () -> Void
    let onPauseReview: () -> Void
    let onScrub: (Float) -> Void
    let onRequestDiscard: () -> Void
    let onRequestSave: () -> Void

    var body: some View {
        HStack {
            Spacer(minLength: 0)
            transportContent
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.vertical, compact ? 8 : 14)
    }

    @ViewBuilder
    private var transportContent: some View {
        switch state {
        case .ready, .permissionDenied:
            RecordButton(
                isRecording: false,
                size: compact ? Dimens.recordFabDetail : Dimens.recordFabLarge,
                pulseWhenIdle: isReadyState,
                haloWidth: 6,
                action: onStart
            )

        case .recording(let session, _):
            GlassPill {
                TransportCircleButton(
                    systemImage: "xmark",
                    tint: colors.destructive,
                    accessibilityLabel: "Discard",
                    action: onRequestDiscard
                )

                TransportSavePill(action: onRequestSave)

                Button(action: onPause) {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(colors.onAccent)
                        .frame(width: 38, height: 38)
                        .background(colors.record, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Pause recording")

                StoreLiveWaveform(
                    store: store,
                    isRecording: true,
                    streamID: session.takeId,
                    barCount: 32,
                    height: 30
                )
                .frame(maxWidth: .infinity)

                TransportElapsedLabel(store: store)
            }

        case .paused(_, let elapsedMs, let review, _),
             .reviewing(_, let elapsedMs, let review, _):
            let isPlaying = review.isPlaying

            GlassPill {
                TransportCircleButton(
                    systemImage: "xmark",
                    tint: colors.destructive,
                    accessibilityLabel: "Discard",
                    action: onRequestDiscard
                )

                TransportSavePill(action: onRequestSave)

                TransportCircleButton(
                    systemImage: isPlaying ? "pause.fill" : "play.fill",
                    tint: colors.text,
                    accessibilityLabel: isPlaying ? "Pause review" : "Play review",
                    action: isPlaying ? onPauseReview : onPlayReview
                )

                RecordButton(
                    isRecording: false,
                    size: 38,
                    haloWidth: 3,
                    action: onResume
                )

                ReviewSeekableWaveformLeaf(
                    store: store,
                    barCount: 32,
                    height: 30,
                    onScrub: onScrub
                )
                .frame(maxWidth: .infinity)

                TransportReviewElapsedLabel(store: store, fallbackMs: elapsedMs)
            }

        case .interrupted:
            GlassPill {
                SecondaryButton("Discard", destructive: true, compact: true, action: onRequestDiscard)
                SecondaryButton("Resume", compact: true, action: onResume)
                PrimaryButton("Save", compact: true, action: onRequestSave)
            }

        default:
            Color.clear
                .frame(height: Dimens.recordFab)
        }
    }

    private var isReadyState: Bool {
        if case .ready = state { return true }
        return false
    }
}

private struct TransportCircleButton: View {
    @Environment(\.semanticColors) private var colors

    let systemImage: String
    let tint: Color
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(colors.surface, in: Circle())
                .overlay {
                    Circle().strokeBorder(colors.divider, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

private struct TransportSavePill: View {
    @Environment(\.semanticColors) private var colors

    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                Text("Save")
                    .font(SongPadFonts.body(size: 13, weight: .semibold, relativeTo: .caption))
            }
            .foregroundStyle(colors.onAccent)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(colors.accent, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Save take")
    }
}

// MARK: - Save-to-Song / New-Song / Take-Name Sheet

private struct SaveTakeSheet: View {
    private enum DestinationMode: String, CaseIterable, Hashable {
        case unfiled
        case existingSong
        case newSong

        var label: String {
            switch self {
            case .unfiled: return "Unfiled"
            case .existingSong: return "Existing song"
            case .newSong: return "New song"
            }
        }
    }

    @Environment(\.semanticColors) private var colors
    @Environment(\.dismiss) private var dismiss

    let takeType: TakeType
    let boundSongId: String?
    let boundSongName: String?
    let availableSongs: [Song]
    let onSave: (_ takeName: String, _ selectedSongId: String?, _ newSongName: String?) -> Void

    @State private var takeName = ""
    @State private var destinationMode: DestinationMode
    @State private var selectedSongId: String?
    @State private var newSongName = ""

    init(
        takeType: TakeType,
        boundSongId: String?,
        boundSongName: String?,
        availableSongs: [Song],
        onSave: @escaping (_ takeName: String, _ selectedSongId: String?, _ newSongName: String?) -> Void
    ) {
        self.takeType = takeType
        self.boundSongId = boundSongId
        self.boundSongName = boundSongName
        self.availableSongs = availableSongs
        self.onSave = onSave
        self.destinationMode = boundSongId != nil ? .existingSong : .unfiled
        self.selectedSongId = boundSongId ?? availableSongs.first?.id
    }

    private var defaultPlaceholder: String {
        "\(AutoIncrementNaming.takePrefix(takeType)) (auto)"
    }

    private var canSave: Bool {
        switch destinationMode {
        case .unfiled:
            return true
        case .existingSong:
            return selectedSongId != nil
        case .newSong:
            return !newSongName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.lg) {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("TAKE NAME")
                            .font(SongPadFonts.labelSmall)
                            .foregroundStyle(colors.textSecondary)

                        TextField(defaultPlaceholder, text: $takeName)
                            .font(SongPadFonts.bodyLarge)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(colors.surface, in: RoundedRectangle(cornerRadius: Radii.md, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: Radii.md, style: .continuous)
                                    .strokeBorder(colors.divider, lineWidth: 1)
                            }
                    }

                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        Text("SAVE TO")
                            .font(SongPadFonts.labelSmall)
                            .foregroundStyle(colors.textSecondary)

                        HStack(spacing: 8) {
                            ForEach(DestinationMode.allCases, id: \.self) { mode in
                                FilterPill(
                                    mode.label,
                                    selected: destinationMode == mode,
                                    enabled: mode != .existingSong || !availableSongs.isEmpty || boundSongId != nil
                                ) {
                                    destinationMode = mode
                                }
                            }
                        }
                    }

                    switch destinationMode {
                    case .unfiled:
                        Text("Saved in Unfiled takes so you can assign it to a song later.")
                            .font(SongPadFonts.bodySmall)
                            .foregroundStyle(colors.textSecondary)

                    case .existingSong:
                        if availableSongs.isEmpty, let boundSongName {
                            Text("Saving to \(boundSongName)")
                                .font(SongPadFonts.bodyMedium)
                                .foregroundStyle(colors.text)
                        } else {
                            SheetOptionGroup {
                                ForEach(availableSongs, id: \.id) { song in
                                    SheetOptionRow(
                                        label: song.name,
                                        leadingSystemImage: "music.note",
                                        meta: selectedSongId == song.id ? "Selected" : nil,
                                        accent: selectedSongId == song.id,
                                        grouped: true,
                                        showTopDivider: song.id != availableSongs.first?.id
                                    ) {
                                        selectedSongId = song.id
                                    }
                                }
                            }
                        }

                    case .newSong:
                        TextField("Song name", text: $newSongName)
                            .font(SongPadFonts.bodyLarge)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(colors.surface, in: RoundedRectangle(cornerRadius: Radii.md, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: Radii.md, style: .continuous)
                                    .strokeBorder(colors.divider, lineWidth: 1)
                            }
                    }

                    PrimaryButton("Save take", enabled: canSave, fullWidth: true) {
                        let chosenSongId: String? = (destinationMode == .existingSong) ? selectedSongId : nil
                        let chosenNewSong: String? = (destinationMode == .newSong)
                            ? newSongName.trimmingCharacters(in: .whitespacesAndNewlines)
                            : nil
                        onSave(takeName, chosenSongId, chosenNewSong)
                        dismiss()
                    }
                }
                .padding(Spacing.screen)
            }
            .background(colors.bg)
            .navigationTitle("Save take")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
    }
}
