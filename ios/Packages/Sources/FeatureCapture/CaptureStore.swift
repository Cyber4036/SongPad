import Foundation
import Observation
import SongPadModel

/// Formal `@MainActor @Observable` serial MVI state machine for audio + piano + live lyrics capture.
/// All state transitions run through `MviStore` so the capture lifecycle is strictly serialized.
@MainActor
@Observable
public final class CaptureStore {
    public private(set) var state: CaptureState
    /// Discrete screen state that excludes 10 Hz `elapsedMs` and `review.positionMs` ticks so
    /// parent views like `RecordScreen` only re-evaluate on meaningful state transitions.
    public private(set) var discreteState: CaptureState
    public private(set) var liveElapsedMs: Int64 = 0
    public private(set) var liveReview: ReviewPlayback = ReviewPlayback()
    public private(set) var reviewPeaks: [Float] = []
    public private(set) var boundSongId: String?
    public private(set) var standaloneLyricsDocId: String?
    public private(set) var activeSongName: String?
    public private(set) var activeLyrics: LyricsDocument?
    public private(set) var availableSongs: [Song] = []

    public var amplitudesStream: AsyncStream<Float> { engine.amplitudesStream }
    public var effectsStream: AsyncStream<CaptureEffect> { mviStore.effectsStream }

    @ObservationIgnored private let engine: any AudioRecorderEngine
    @ObservationIgnored private let playback: any PlaybackController
    @ObservationIgnored private let midi: any MidiCaptureEngine
    @ObservationIgnored private let midiBinder: any MidiTakeBinder
    @ObservationIgnored private let piano: any PianoSamplerEngine
    @ObservationIgnored private let settings: any SettingsRepository
    @ObservationIgnored private let startRecording: StartRecordingUseCase
    @ObservationIgnored private let finalizeTake: FinalizeTakeUseCase
    @ObservationIgnored private let discardRecording: DiscardRecordingUseCase
    @ObservationIgnored private let songs: any SongRepository
    @ObservationIgnored private let lyricsRepo: any LyricsRepository
    @ObservationIgnored private let permissionService: any MicrophonePermissionServicing
    @ObservationIgnored private let storageProbe: (any StorageProbe)?
    @ObservationIgnored private let logger: any Logger

    @ObservationIgnored private let mviStore: MviStore<CaptureState, CaptureIntent, CaptureEffect>
    @ObservationIgnored private let taskBag = TaskBag()

    @ObservationIgnored private var initialSongId: String?
    @ObservationIgnored private var autoStartPending: Bool = false
    @ObservationIgnored private var boundInitialized: Bool = false
    @ObservationIgnored private var lastArmedMode: TakeType?
    @ObservationIgnored private var peakBuffer: [Float] = []

    @ObservationIgnored private var songNameTask: Task<Void, Never>?
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?
    @ObservationIgnored private var lyricsAutosaveTask: Task<Void, Never>?
    @ObservationIgnored private var pendingLyricsEdit: (sectionId: String, text: String)?

    public init(
        engine: any AudioRecorderEngine,
        playback: any PlaybackController,
        midi: any MidiCaptureEngine,
        midiBinder: any MidiTakeBinder = NoopMidiTakeBinder(),
        piano: any PianoSamplerEngine,
        settings: any SettingsRepository,
        startRecording: StartRecordingUseCase,
        finalizeTake: FinalizeTakeUseCase,
        discardRecording: DiscardRecordingUseCase,
        songs: any SongRepository,
        lyrics: any LyricsRepository,
        permissionService: any MicrophonePermissionServicing = MicrophonePermissionService(),
        storageProbe: (any StorageProbe)? = nil,
        logger: any Logger = NoopLogger.shared
    ) {
        let initial = CaptureState.ready(
            type: .voice,
            songId: nil,
            permission: .unknown,
            qualityMode: settings.currentQualityMode
        )
        let weakBox = WeakCaptureBox()

        self.state = initial
        self.discreteState = initial.withoutLiveTicks
        self.engine = engine
        self.playback = playback
        self.midi = midi
        self.midiBinder = midiBinder
        self.piano = piano
        self.settings = settings
        self.startRecording = startRecording
        self.finalizeTake = finalizeTake
        self.discardRecording = discardRecording
        self.songs = songs
        self.lyricsRepo = lyrics
        self.permissionService = permissionService
        self.storageProbe = storageProbe
        self.logger = logger
        self.mviStore = MviStore(initialState: initial) { store, intent in
            await weakBox.handle(intent: intent, on: store)
        }
        weakBox.target = self

        // Preload piano samples immediately on screen entry, never gated behind Piano mode toggle.
        piano.loadAsync()
        startObservers()
    }

    deinit {
        taskBag.cancelAll()
        piano.disarm()
    }

    public func dispatch(_ intent: CaptureIntent) {
        mviStore.dispatch(intent)
    }

    /// Suspends until all previously dispatched intents have completed reducing on the serial queue.
    public func flush() async {
        await mviStore.flush()
    }

    public func bind(songId: String?, initialType: TakeType = .voice, autoStart: Bool = false) {
        if !boundInitialized {
            boundInitialized = true
            initialSongId = songId
            boundSongId = songId
            autoStartPending = autoStart
            mviStore.reduce { current in
                if case .ready(_, _, let permission, let mode) = current {
                    return .ready(type: initialType, songId: songId, permission: permission, qualityMode: mode)
                }
                return current
            }
            applyState(mviStore.current)
            restartTargetObservers()

            if autoStartPending,
               case .ready(_, _, let permission, _) = mviStore.current,
               permission == .granted {
                autoStartPending = false
                mviStore.dispatch(.start)
            }
        } else if initialSongId != songId || boundSongId != songId {
            initialSongId = songId
            boundSongId = songId
            mviStore.reduce { current in
                if case .ready(let type, _, let permission, let mode) = current {
                    return .ready(type: type, songId: songId, permission: permission, qualityMode: mode)
                }
                return current
            }
            applyState(mviStore.current)
            restartTargetObservers()
        }
    }

    public func refreshMicrophonePermission() {
        let status = permissionService.currentStatus()
        dispatch(.permissionResult(status))
    }

    public func requestMicrophonePermissionIfNeeded() async {
        let result = await permissionService.requestPermission()
        dispatch(.permissionResult(result))
    }

    public func openAppSettings() {
        permissionService.openAppSettings()
    }

    // MARK: - Song & Live Lyrics Coordination

    public func ensureStandaloneLyricsForCapture() async {
        guard boundSongId == nil, standaloneLyricsDocId == nil else { return }
        if case .success(let doc) = await lyricsRepo.createStandalone() {
            guard boundSongId == nil, standaloneLyricsDocId == nil else {
                _ = await lyricsRepo.deleteDocument(documentId: doc.id)
                return
            }
            standaloneLyricsDocId = doc.id
            restartTargetObservers()
        }
    }

    public func selectSongForCapture(_ songId: String?) async {
        let standaloneId = standaloneLyricsDocId
        initialSongId = songId
        boundSongId = songId
        if songId != nil {
            standaloneLyricsDocId = nil
        }
        restartTargetObservers()

        if let songId, let standaloneId {
            await flushPendingLyricsEdit()
            if let doc = await lyricsRepo.getDocumentById(standaloneId), doc.hasNonEmptyText {
                _ = await lyricsRepo.assignToSong(documentId: standaloneId, songId: songId)
            } else {
                _ = await lyricsRepo.deleteDocument(documentId: standaloneId)
            }
        }

        mviStore.reduce { current in
            switch current {
            case .ready(let type, _, let perm, let mode):
                return .ready(type: type, songId: songId, permission: perm, qualityMode: mode)
            case .recording(let session, let elapsed):
                let updated = CaptureSession(takeId: session.takeId, type: session.type, songId: songId, qualityMode: session.qualityMode, startedAtMillis: session.startedAtMillis)
                return .recording(session: updated, elapsedMs: elapsed)
            case .paused(let session, let elapsed, let review, let confirm):
                let updated = CaptureSession(takeId: session.takeId, type: session.type, songId: songId, qualityMode: session.qualityMode, startedAtMillis: session.startedAtMillis)
                return .paused(session: updated, elapsedMs: elapsed, review: review, confirmDiscard: confirm)
            case .reviewing(let session, let elapsed, let review, let confirm):
                let updated = CaptureSession(takeId: session.takeId, type: session.type, songId: songId, qualityMode: session.qualityMode, startedAtMillis: session.startedAtMillis)
                return .reviewing(session: updated, elapsedMs: elapsed, review: review, confirmDiscard: confirm)
            default:
                return current
            }
        }
        applyState(mviStore.current)
    }

    @discardableResult
    public func createSongForCapture(name: String) async -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        switch await songs.create(name: trimmed) {
        case .success(let song):
            await selectSongForCapture(song.id)
            let existing = await lyricsRepo.observeDocument(songId: song.id).firstValue() ?? nil
            if existing == nil || existing?.sections.isEmpty == true {
                _ = await lyricsRepo.insertSection(songId: song.id, tag: .verse, customLabel: nil, atIndex: nil)
            }
            return song.id
        case .failure(let error):
            logger.error(Self.tag, error.domainError)
            return nil
        }
    }

    public func editLyricsSection(sectionId: String, text: String) {
        lyricsRepo.saveSectionDraft(sectionId: sectionId, bodyText: text)
        pendingLyricsEdit = (sectionId, text)
        lyricsAutosaveTask?.cancel()
        lyricsAutosaveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, let self else { return }
            _ = await self.lyricsRepo.updateSectionText(sectionId: sectionId, bodyText: text)
            if self.pendingLyricsEdit?.sectionId == sectionId {
                self.pendingLyricsEdit = nil
            }
        }
        if let task = lyricsAutosaveTask {
            taskBag.track(task)
        }
    }

    public func flushLyricsDrafts() async {
        await flushPendingLyricsEdit()
    }

    public func finishStandaloneLyricsSession() async {
        await flushPendingLyricsEdit()
        if let docId = standaloneLyricsDocId {
            if let doc = await lyricsRepo.getDocumentById(docId), !doc.hasNonEmptyText {
                _ = await lyricsRepo.deleteDocument(documentId: docId)
                standaloneLyricsDocId = nil
                activeLyrics = nil
            }
        }
    }

    public func insertLyricsSection(tag: SectionTag = .verse, customLabel: String? = nil) async {
        if let songId = boundSongId {
            _ = await lyricsRepo.insertSection(songId: songId, tag: tag, customLabel: customLabel, atIndex: nil)
        } else if let docId = standaloneLyricsDocId {
            _ = await lyricsRepo.insertSectionInDocument(documentId: docId, tag: tag, customLabel: customLabel, atIndex: nil)
        } else if case .success(let doc) = await lyricsRepo.createStandalone() {
            standaloneLyricsDocId = doc.id
            restartTargetObservers()
            if tag != .verse || customLabel != nil {
                _ = await lyricsRepo.insertSectionInDocument(documentId: doc.id, tag: tag, customLabel: customLabel, atIndex: nil)
            }
        }
    }

    public func retagLyricsSection(sectionId: String, tag: SectionTag, customLabel: String? = nil) async {
        _ = await lyricsRepo.updateSectionTag(sectionId: sectionId, tag: tag, customLabel: customLabel)
    }

    public func deleteLyricsSection(sectionId: String) async {
        _ = await lyricsRepo.deleteSection(sectionId: sectionId)
    }

    // MARK: - Stream Observers

    private func startObservers() {
        let engineStateStream = engine.stateStream
        taskBag.track(Task { [weak self] in
            for await recordingState in engineStateStream {
                if Task.isCancelled { break }
                self?.dispatch(.engineChanged(recordingState))
            }
        })

        let playbackStateStream = playback.stateStream
        taskBag.track(Task { [weak self] in
            for await playbackState in playbackStateStream {
                if Task.isCancelled { break }
                self?.dispatch(.playbackChanged(playbackState))
            }
        })

        let ampStream = engine.amplitudesStream
        taskBag.track(Task { [weak self] in
            for await amp in ampStream {
                if Task.isCancelled { break }
                guard let self else { return }
                if case .recording = self.mviStore.current {
                    self.peakBuffer.append(amp)
                    if self.peakBuffer.count % 10 == 0 {
                        self.reviewPeaks = self.peakBuffer
                    }
                }
            }
        })

        let qualityStream = settings.qualityModeStream
        taskBag.track(Task { [weak self] in
            for await mode in qualityStream {
                if Task.isCancelled { break }
                guard let self else { return }
                self.mviStore.reduce { current in
                    if case .ready(let type, let songId, let perm, _) = current {
                        return .ready(type: type, songId: songId, permission: perm, qualityMode: mode)
                    }
                    return current
                }
                self.applyState(self.mviStore.current)
            }
        })

        let songsStream = songs.observeSongs(filter: .all)
        taskBag.track(Task { [weak self] in
            for await list in songsStream {
                if Task.isCancelled { break }
                self?.availableSongs = list
            }
        })
    }

    private func restartTargetObservers() {
        songNameTask?.cancel()
        lyricsTask?.cancel()

        if let songId = boundSongId {
            let songStream = songs.observeSong(songId: songId)
            let t1 = Task { [weak self] in
                for await detail in songStream {
                    if Task.isCancelled { break }
                    self?.activeSongName = detail?.song.name
                }
            }
            songNameTask = t1
            taskBag.track(t1)

            let docStream = lyricsRepo.observeDocument(songId: songId)
            let t2 = Task { [weak self] in
                for await doc in docStream {
                    if Task.isCancelled { break }
                    self?.activeLyrics = doc
                }
            }
            lyricsTask = t2
            taskBag.track(t2)
        } else {
            activeSongName = nil
            if let docId = standaloneLyricsDocId {
                let docStream = lyricsRepo.observeDocumentById(docId)
                let t2 = Task { [weak self] in
                    for await doc in docStream {
                        if Task.isCancelled { break }
                        self?.activeLyrics = doc
                    }
                }
                lyricsTask = t2
                taskBag.track(t2)
            } else {
                activeLyrics = nil
            }
        }
    }

    private func flushPendingLyricsEdit() async {
        lyricsAutosaveTask?.cancel()
        lyricsAutosaveTask = nil
        if let pending = pendingLyricsEdit {
            pendingLyricsEdit = nil
            _ = await lyricsRepo.updateSectionText(sectionId: pending.sectionId, bodyText: pending.text)
        }
        _ = await lyricsRepo.flushDrafts()
    }

    // MARK: - Serial MVI Reducer

    fileprivate func handle(intent: CaptureIntent, on store: MviStore<CaptureState, CaptureIntent, CaptureEffect>) async {
        switch intent {
        case .selectType(let nextType):
            let previous = store.current
            store.reduce { current in
                switch current {
                case .ready(_, let songId, let perm, let mode):
                    return .ready(type: nextType, songId: songId, permission: perm, qualityMode: mode)
                case .recording(let session, let elapsed):
                    let updated = CaptureSession(takeId: session.takeId, type: nextType, songId: session.songId, qualityMode: session.qualityMode, startedAtMillis: session.startedAtMillis)
                    return .recording(session: updated, elapsedMs: elapsed)
                case .paused(let session, let elapsed, let review, let confirm):
                    let updated = CaptureSession(takeId: session.takeId, type: nextType, songId: session.songId, qualityMode: session.qualityMode, startedAtMillis: session.startedAtMillis)
                    return .paused(session: updated, elapsedMs: elapsed, review: review, confirmDiscard: confirm)
                default:
                    return current
                }
            }
            switch previous {
            case .recording(let prevSession, _) where prevSession.type == .voice && nextType != .voice:
                midiBinder.beginTake(prevSession.takeId)
            case .paused(let prevSession, _, _, _) where prevSession.type == .voice && nextType != .voice:
                midiBinder.beginTake(prevSession.takeId)
            default:
                break
            }

        case .permissionResult(let permission):
            await onPermission(permission, on: store)

        case .start:
            await onStart(on: store)

        case .pause:
            await onPause(on: store)

        case .resume:
            await onResume(on: store)

        case .playReview:
            onPlayReview(on: store)

        case .pauseReview:
            playback.pause()

        case .scrub(let fraction):
            onScrub(fraction, on: store)

        case .save(let takeName, let newSongName):
            await onSave(takeName: takeName, newSongName: newSongName, on: store)

        case .requestDiscard:
            await onRequestDiscard(on: store)

        case .confirmDiscard:
            await onConfirmDiscard(on: store)

        case .cancelDiscard:
            store.reduce { $0.withConfirmDiscard(false) }

        case .reset:
            await onReset(on: store)

        case .keyDown(let note, let velocity, let eventTimeNanos):
            let current = store.current
            if current.isPianoLayerActive {
                if current.isCapturingPiano {
                    midi.onKeyDown(note: note, velocity: velocity, eventTimeNanos: eventTimeNanos)
                }
                piano.noteOn(note: note, velocity: velocity)
            }

        case .keyUp(let note, let eventTimeNanos):
            let current = store.current
            if current.isPianoLayerActive {
                if current.isCapturingPiano {
                    midi.onKeyUp(note: note, eventTimeNanos: eventTimeNanos)
                }
                piano.noteOff(note: note)
            }

        case .engineChanged(let engineState):
            onEngineChanged(engineState, on: store)

        case .playbackChanged(let playbackState):
            onPlaybackChanged(playbackState, on: store)
        }

        applyState(store.current)
    }

    private func onPermission(_ permission: PermissionState, on store: MviStore<CaptureState, CaptureIntent, CaptureEffect>) async {
        store.reduce { current in
            switch permission {
            case .granted:
                switch current {
                case .ready(let type, let songId, _, let mode):
                    return .ready(type: type, songId: songId, permission: .granted, qualityMode: mode)
                case .permissionDenied(let type, let songId, _):
                    return .ready(type: type, songId: songId, permission: .granted, qualityMode: current.qualityModeOrDefault)
                default:
                    return current
                }
            case .permanentlyDenied:
                if current.isIdle {
                    return .permissionDenied(type: current.type, songId: current.songId, permanent: true)
                }
                return current
            case .denied, .needsRationale:
                if current.isIdle {
                    return .permissionDenied(type: current.type, songId: current.songId, permanent: false)
                }
                return current
            case .unknown:
                if case .ready(let type, let songId, _, let mode) = current {
                    return .ready(type: type, songId: songId, permission: .unknown, qualityMode: mode)
                }
                return current
            }
        }
        applyState(store.current)

        if autoStartPending {
            switch permission {
            case .granted:
                autoStartPending = false
                await onStart(on: store)
            case .unknown:
                store.emit(.requestMicrophonePermission)
            case .denied, .needsRationale, .permanentlyDenied:
                autoStartPending = false
            }
        }
    }

    private func onStart(on store: MviStore<CaptureState, CaptureIntent, CaptureEffect>) async {
        let current = store.current
        if case .permissionDenied(_, _, let permanent) = current {
            autoStartPending = true
            store.emit(permanent ? .openAppSettings : .requestMicrophonePermission)
            return
        }
        guard case .ready(let type, let songId, let permission, _) = current else { return }
        if permission != .granted {
            autoStartPending = true
            store.emit(.requestMicrophonePermission)
            return
        }
        autoStartPending = false
        peakBuffer.removeAll(keepingCapacity: true)
        reviewPeaks = []

        let targetSongId = songId ?? boundSongId
        if let storageProbe {
            let free = storageProbe.freeBytes()
            if free < AudioFormat.lowStorageBytes {
                store.reduce { _ in .lowStorage(type: type, songId: targetSongId, freeBytes: free) }
                return
            }
        }

        switch await startRecording.invoke(type: type, songId: targetSongId) {
        case .success(let session):
            if session.type != .voice {
                _ = piano.arm(mode: session.type)
                lastArmedMode = session.type
                midiBinder.beginTake(session.takeId)
            }
            store.reduce { _ in .recording(session: session, elapsedMs: 0) }
        case .failure(let error):
            store.reduce { _ in failedState(error.domainError, type: type, songId: targetSongId) }
        }
    }

    private func onPause(on store: MviStore<CaptureState, CaptureIntent, CaptureEffect>) async {
        guard case .recording(let session, let elapsedMs) = store.current else { return }
        switch await engine.pause() {
        case .success:
            if !peakBuffer.isEmpty {
                reviewPeaks = peakBuffer
            }
            store.reduce { _ in
                .paused(
                    session: session,
                    elapsedMs: elapsedMs,
                    review: ReviewPlayback(positionMs: 0, durationMs: elapsedMs, isPlaying: false),
                    confirmDiscard: false
                )
            }
        case .failure(let error):
            logger.error(Self.tag, error.domainError)
        }
    }

    private func onResume(on store: MviStore<CaptureState, CaptureIntent, CaptureEffect>) async {
        let session: CaptureSession
        let elapsedMs: Int64
        switch store.current {
        case .paused(let s, let e, _, _),
             .reviewing(let s, let e, _, _),
             .interrupted(let s, _, let e, _):
            session = s
            elapsedMs = e
        default:
            return
        }

        if playback.currentState.sourceOrNull?.takeId == session.takeId {
            playback.stop()
        }

        switch await engine.resume() {
        case .success:
            if session.type != .voice {
                _ = piano.arm(mode: session.type)
                lastArmedMode = session.type
                midiBinder.beginTake(session.takeId)
            }
            store.reduce { _ in .recording(session: session, elapsedMs: elapsedMs) }
        case .failure(let error):
            logger.error(Self.tag, error.domainError)
            store.emit(.message(text: "Couldn't resume. Try again or save what you have."))
        }
    }

    private func onPlayReview(on store: MviStore<CaptureState, CaptureIntent, CaptureEffect>) {
        let session: CaptureSession
        let review: ReviewPlayback
        switch store.current {
        case .paused(let s, _, let r, _):
            session = s
            review = r
        case .reviewing(let s, _, let r, _):
            session = s
            review = r
        default:
            return
        }

        let currentPlayback = playback.currentState
        if case .paused(let source, _, _) = currentPlayback, source.takeId == session.takeId {
            playback.play(source: source)
            return
        }

        let bytes = AudioFormat.bytesForFrames(engine.currentFramesWritten)
        playback.play(source: .inFlightPcm(takeId: session.takeId, relativePath: session.pcmTmpPath, byteLength: bytes))
        if review.positionMs > 0 {
            playback.seekTo(positionMs: review.positionMs)
        }
    }

    private func onScrub(_ fraction: Float, on store: MviStore<CaptureState, CaptureIntent, CaptureEffect>) {
        let session: CaptureSession
        let elapsedMs: Int64
        let review: ReviewPlayback
        switch store.current {
        case .paused(let s, let e, let r, _):
            session = s
            elapsedMs = e
            review = r
        case .reviewing(let s, let e, let r, _):
            session = s
            elapsedMs = e
            review = r
        default:
            return
        }

        let duration = review.durationMs > 0 ? review.durationMs : elapsedMs
        let clamped = min(max(fraction, 0), 1)
        let position = Int64(Double(clamped) * Double(duration))

        if playback.currentState.sourceOrNull?.takeId == session.takeId {
            playback.seekTo(positionMs: position)
        }

        store.reduce { current in
            switch current {
            case .paused(let s, let e, let r, let c):
                let nextReview = ReviewPlayback(positionMs: position, durationMs: r.durationMs > 0 ? r.durationMs : e, isPlaying: r.isPlaying)
                return .paused(session: s, elapsedMs: e, review: nextReview, confirmDiscard: c)
            case .reviewing(let s, let e, let r, let c):
                let nextReview = ReviewPlayback(positionMs: position, durationMs: r.durationMs > 0 ? r.durationMs : e, isPlaying: r.isPlaying)
                return .reviewing(session: s, elapsedMs: e, review: nextReview, confirmDiscard: c)
            default:
                return current
            }
        }
    }

    private func onSave(takeName: String, newSongName: String?, on store: MviStore<CaptureState, CaptureIntent, CaptureEffect>) async {
        let session: CaptureSession
        switch store.current {
        case .recording(let s, _),
             .paused(let s, _, _, _),
             .reviewing(let s, _, _, _),
             .interrupted(let s, _, _, _):
            session = s
        default:
            return
        }

        if playback.currentState.sourceOrNull?.takeId == session.takeId {
            playback.stop()
        }

        await flushPendingLyricsEdit()

        let resolvedSession: CaptureSession
        if session.songId == nil, let boundSongId {
            resolvedSession = CaptureSession(
                takeId: session.takeId,
                type: session.type,
                songId: boundSongId,
                qualityMode: session.qualityMode,
                startedAtMillis: session.startedAtMillis
            )
        } else {
            resolvedSession = session
        }

        store.reduce { _ in .saving(session: resolvedSession) }
        applyState(store.current)

        switch await finalizeTake.invoke(session: resolvedSession, takeName: takeName, newSongName: newSongName) {
        case .success(let take):
            if let standaloneId = standaloneLyricsDocId,
               let doc = await lyricsRepo.getDocumentById(standaloneId) {
                if !doc.hasNonEmptyText {
                    _ = await lyricsRepo.deleteDocument(documentId: standaloneId)
                    standaloneLyricsDocId = nil
                } else if let targetSongId = take.songId {
                    _ = await lyricsRepo.assignToSong(documentId: standaloneId, songId: targetSongId)
                    standaloneLyricsDocId = nil
                }
            }
            store.reduce { _ in .saved(take: take) }
            if let targetSongId = take.songId {
                store.emit(.navigateToSong(songId: targetSongId))
            } else {
                store.emit(.finished)
            }
        case .failure(let error):
            let domainErr = error.domainError
            logger.error(Self.tag, domainErr)
            store.reduce { _ in .failed(error: domainErr, type: resolvedSession.type, songId: resolvedSession.songId) }
        }
    }

    private func onRequestDiscard(on store: MviStore<CaptureState, CaptureIntent, CaptureEffect>) async {
        if case .recording(let session, let elapsedMs) = store.current {
            if elapsedMs <= 0 {
                await onConfirmDiscard(on: store)
                return
            }
            _ = await engine.pause()
            if !peakBuffer.isEmpty {
                reviewPeaks = peakBuffer
            }
            store.reduce { _ in
                .paused(
                    session: session,
                    elapsedMs: elapsedMs,
                    review: ReviewPlayback(positionMs: 0, durationMs: elapsedMs, isPlaying: false),
                    confirmDiscard: true
                )
            }
            return
        }
        store.reduce { $0.withConfirmDiscard(true) }
    }

    private func onConfirmDiscard(on store: MviStore<CaptureState, CaptureIntent, CaptureEffect>) async {
        let current = store.current
        if case .ready = current { return }
        if case .discarded = current { return }

        let type = current.type
        let songId = current.songId
        playback.stop()
        if case .failure(let error) = await discardRecording.invoke() {
            logger.error(Self.tag, error.domainError)
        }
        peakBuffer.removeAll(keepingCapacity: true)
        reviewPeaks = []
        store.reduce { _ in .discarded(type: type, songId: songId) }
    }

    private func onReset(on store: MviStore<CaptureState, CaptureIntent, CaptureEffect>) async {
        let current = store.current
        let mode = await settings.qualityModeStream.firstValue() ?? settings.currentQualityMode
        if engine.currentState != .idle {
            _ = await discardRecording.invoke()
        }
        let permission: PermissionState
        if case .permissionDenied = current {
            permission = .unknown
        } else {
            permission = .granted
        }
        let targetSongId = current.songId ?? boundSongId ?? initialSongId
        store.reduce { _ in
            .ready(type: current.type, songId: targetSongId, permission: permission, qualityMode: mode)
        }
    }

    private func onEngineChanged(_ engineState: RecordingState, on store: MviStore<CaptureState, CaptureIntent, CaptureEffect>) {
        switch engineState {
        case .recording(let elapsedMs):
            store.reduce { current in
                if case .recording(let session, _) = current {
                    return .recording(session: session, elapsedMs: elapsedMs)
                }
                return current
            }
        case .interrupted(let reason):
            if case .reviewing(let session, _, _, _) = store.current,
               playback.currentState.sourceOrNull?.takeId == session.takeId {
                playback.stop()
            }
            store.reduce { current in
                switch current {
                case .recording(let session, let elapsed),
                     .paused(let session, let elapsed, _, _),
                     .reviewing(let session, let elapsed, _, _):
                    // Never auto-resume after interruption; surface explicit user controls.
                    return .interrupted(session: session, reason: reason, elapsedMs: elapsed, confirmDiscard: false)
                default:
                    return current
                }
            }
        case .failed(let error):
            store.reduce { current in
                switch current {
                case .recording, .paused, .reviewing, .interrupted:
                    return .failed(error: error, type: current.type, songId: current.songId)
                default:
                    return current
                }
            }
        case .idle, .paused:
            break
        }
    }

    private func onPlaybackChanged(_ playbackState: PlaybackState, on store: MviStore<CaptureState, CaptureIntent, CaptureEffect>) {
        let takeId: String
        switch store.current {
        case .paused(let session, _, _, _),
             .reviewing(let session, _, _, _):
            takeId = session.takeId
        default:
            return
        }

        if case .idle = playbackState {
            store.reduce { current in
                guard case .reviewing(let session, let elapsed, let review, let confirm) = current else {
                    return current
                }
                return .paused(
                    session: session,
                    elapsedMs: elapsed,
                    review: ReviewPlayback(positionMs: review.positionMs, durationMs: review.durationMs, isPlaying: false),
                    confirmDiscard: confirm
                )
            }
            return
        }

        guard case .inFlightPcm(let sourceTakeId, _, _)? = playbackState.sourceOrNull,
              sourceTakeId == takeId else {
            return
        }

        store.reduce { current in
            let session: CaptureSession
            let elapsed: Int64
            let review: ReviewPlayback
            let confirm: Bool
            switch current {
            case .paused(let s, let e, let r, let c),
                 .reviewing(let s, let e, let r, let c):
                session = s
                elapsed = e
                review = r
                confirm = c
            default:
                return current
            }

            switch playbackState {
            case .playing(_, let positionMs, let durationMs):
                let resolvedDuration = durationMs > 0 ? durationMs : elapsed
                return .reviewing(session: session, elapsedMs: elapsed, review: ReviewPlayback(positionMs: positionMs, durationMs: resolvedDuration, isPlaying: true), confirmDiscard: confirm)
            case .loading:
                return .reviewing(session: session, elapsedMs: elapsed, review: ReviewPlayback(positionMs: review.positionMs, durationMs: review.durationMs, isPlaying: true), confirmDiscard: confirm)
            case .paused(_, let positionMs, let durationMs):
                let resolvedDuration = durationMs > 0 ? durationMs : elapsed
                return .paused(session: session, elapsedMs: elapsed, review: ReviewPlayback(positionMs: positionMs, durationMs: resolvedDuration, isPlaying: false), confirmDiscard: confirm)
            case .ended(_, let durationMs):
                let resolvedDuration = durationMs > 0 ? durationMs : elapsed
                return .paused(session: session, elapsedMs: elapsed, review: ReviewPlayback(positionMs: 0, durationMs: resolvedDuration, isPlaying: false), confirmDiscard: confirm)
            case .error(_, let error):
                logger.error(Self.tag, error)
                return .paused(session: session, elapsedMs: elapsed, review: ReviewPlayback(positionMs: review.positionMs, durationMs: review.durationMs, isPlaying: false), confirmDiscard: confirm)
            case .idle:
                return .paused(session: session, elapsedMs: elapsed, review: ReviewPlayback(positionMs: review.positionMs, durationMs: review.durationMs, isPlaying: false), confirmDiscard: confirm)
            }
        }
    }

    // MARK: - Helpers

    private func applyState(_ nextState: CaptureState) {
        if state != nextState {
            state = nextState
        }
        let nextDiscrete = nextState.withoutLiveTicks
        if discreteState != nextDiscrete {
            discreteState = nextDiscrete
        }
        let nextElapsed = nextState.elapsedMs
        if liveElapsedMs != nextElapsed {
            liveElapsedMs = nextElapsed
        }
        let nextReview: ReviewPlayback
        switch nextState {
        case .paused(_, _, let review, _), .reviewing(_, _, let review, _):
            nextReview = review
        default:
            nextReview = ReviewPlayback()
        }
        if liveReview != nextReview {
            liveReview = nextReview
        }
        let desiredMode: TakeType? = nextState.isPianoLayerActive ? nextState.type : nil
        if desiredMode != lastArmedMode {
            lastArmedMode = desiredMode
            if let desiredMode {
                _ = piano.arm(mode: desiredMode)
            } else {
                piano.disarm()
            }
        }
    }

    private func failedState(_ error: any DomainError, type: TakeType, songId: String?) -> CaptureState {
        if let captureError = error as? CaptureError {
            switch captureError {
            case .lowStorage(let freeBytes):
                return .lowStorage(type: type, songId: songId, freeBytes: freeBytes)
            case .permissionDenied:
                return .permissionDenied(type: type, songId: songId, permanent: false)
            default:
                break
            }
        }
        logger.error(Self.tag, error)
        return .failed(error: error, type: type, songId: songId)
    }

    private static let tag = "CaptureStore"
}

// MARK: - Concurrency Helpers

@MainActor
private final class WeakCaptureBox {
    weak var target: CaptureStore?

    func handle(intent: CaptureIntent, on store: MviStore<CaptureState, CaptureIntent, CaptureEffect>) async {
        await target?.handle(intent: intent, on: store)
    }
}

private final class TaskBag: @unchecked Sendable {
    private let lock = NSLock()
    private var tasks: [Task<Void, Never>] = []

    func track(_ task: Task<Void, Never>) {
        lock.lock()
        tasks.removeAll { $0.isCancelled }
        tasks.append(task)
        lock.unlock()
    }

    func cancelAll() {
        lock.lock()
        let copy = tasks
        tasks.removeAll()
        lock.unlock()
        for task in copy {
            task.cancel()
        }
    }
}
