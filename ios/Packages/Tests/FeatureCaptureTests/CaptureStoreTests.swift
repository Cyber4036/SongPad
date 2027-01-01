import XCTest
@testable import FeatureCapture
import SongPadDataTesting
import SongPadModel

private final class EffectsBox: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [CaptureEffect] = []

    func append(_ effect: CaptureEffect) {
        lock.lock()
        items.append(effect)
        lock.unlock()
    }

    var values: [CaptureEffect] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }

    func clear() {
        lock.lock()
        items.removeAll()
        lock.unlock()
    }
}

private final class FakeMicrophonePermissionService: MicrophonePermissionServicing, @unchecked Sendable {
    private let lock = NSLock()
    private var _status: PermissionState = .unknown
    private var _nextRequestResult: PermissionState = .granted
    private var _openSettingsCount = 0

    var status: PermissionState {
        get { lock.lock(); defer { lock.unlock() }; return _status }
        set { lock.lock(); _status = newValue; lock.unlock() }
    }

    var nextRequestResult: PermissionState {
        get { lock.lock(); defer { lock.unlock() }; return _nextRequestResult }
        set { lock.lock(); _nextRequestResult = newValue; lock.unlock() }
    }

    var openSettingsCount: Int {
        lock.lock(); defer { lock.unlock() }; return _openSettingsCount
    }

    func currentStatus() -> PermissionState {
        status
    }

    func requestPermission() async -> PermissionState {
        let result = nextRequestResult
        status = result
        return result
    }

    @MainActor
    func openAppSettings() {
        lock.lock()
        _openSettingsCount += 1
        lock.unlock()
    }
}

private final class BoundRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _takeIds: [String] = []

    func record(_ takeId: String) {
        lock.lock()
        _takeIds.append(takeId)
        lock.unlock()
    }

    var takeIds: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _takeIds
    }
}

@MainActor
private final class CaptureTestHarness {
    let memStore = InMemoryStore()
    let engine = FakeAudioRecorderEngine()
    let playback = FakePlaybackController()
    let midi = FakeMidiCaptureEngine()
    let piano = FakePianoSamplerEngine()
    let settings = FakeSettingsRepository()
    let takes: FakeTakeRepository
    let songs: FakeSongRepository
    let lyrics: FakeLyricsRepository
    let transcodes = FakeTranscodeScheduler()
    let storage = FakeStorageProbe()
    let permissionService = FakeMicrophonePermissionService()
    let boundRecorder = BoundRecorder()
    let captureStore: CaptureStore
    let effectsBox = EffectsBox()
    private let effectsTask: Task<Void, Never>

    init() async {
        takes = FakeTakeRepository(store: memStore)
        songs = FakeSongRepository(store: memStore)
        lyrics = FakeLyricsRepository(store: memStore)

        let startUC = StartRecordingUseCase(
            engine: engine,
            settings: settings,
            ids: memStore.ids,
            clock: memStore.clock,
            storage: storage
        )
        let finalizeUC = FinalizeTakeUseCase(
            engine: engine,
            midi: midi,
            takes: takes,
            settings: settings,
            transcodes: transcodes
        )
        let discardUC = DiscardRecordingUseCase(engine: engine, midi: midi)

        let recorder = boundRecorder
        captureStore = CaptureStore(
            engine: engine,
            playback: playback,
            midi: midi,
            midiBinder: ClosureMidiTakeBinder { id in recorder.record(id) },
            piano: piano,
            settings: settings,
            startRecording: startUC,
            finalizeTake: finalizeUC,
            discardRecording: discardUC,
            songs: songs,
            lyrics: lyrics,
            permissionService: permissionService,
            storageProbe: storage
        )

        let stream = captureStore.effectsStream
        let box = effectsBox
        effectsTask = Task {
            for await effect in stream {
                box.append(effect)
            }
        }
        await Task.yield()
        await captureStore.flush()
    }

    func tearDown() {
        effectsTask.cancel()
    }

    func grantPermission() async {
        permissionService.status = .granted
        captureStore.dispatch(.permissionResult(.granted))
        await drain()
    }

    func drain() async {
        await Task.yield()
        await captureStore.flush()
        await Task.yield()
    }
}

final class CaptureStoreTests: XCTestCase {
    @MainActor
    func testVerticalSliceStartPauseReviewScrubSaveIntoNewSongAndNavigate() async throws {
        let h = await CaptureTestHarness()
        defer { h.tearDown() }

        await h.grantPermission()
        h.captureStore.dispatch(.start)
        await h.drain()

        guard case .recording(let session, _) = h.captureStore.state else {
            return XCTFail("Expected .recording, got \(h.captureStore.state)")
        }
        XCTAssertTrue(h.boundRecorder.takeIds.isEmpty)

        h.engine.simulateFrames(48_000 * 15)
        await h.drain()
        guard case .recording(_, let elapsedMs) = h.captureStore.state else {
            return XCTFail("Expected .recording")
        }
        XCTAssertEqual(elapsedMs, 15_000)

        h.captureStore.dispatch(.pause)
        await h.drain()
        guard case .paused = h.captureStore.state else {
            return XCTFail("Expected .paused, got \(h.captureStore.state)")
        }

        h.captureStore.dispatch(.playReview)
        await h.drain()
        XCTAssertEqual(h.playback.played.count, 1)
        guard case .inFlightPcm(let playedTakeId, _, let byteLength) = h.playback.played[0] else {
            return XCTFail("Expected PlaybackSource.inFlightPcm")
        }
        XCTAssertEqual(playedTakeId, session.takeId)
        XCTAssertEqual(byteLength, 48_000 * 15 * 2)
        guard case .reviewing = h.captureStore.state else {
            return XCTFail("Expected .reviewing, got \(h.captureStore.state)")
        }

        h.captureStore.dispatch(.scrub(0.5))
        await h.drain()
        guard case .reviewing(_, _, let reviewAfterScrub, _) = h.captureStore.state else {
            return XCTFail("Expected .reviewing after scrub")
        }
        XCTAssertEqual(reviewAfterScrub.positionMs, 7_500)
        XCTAssertEqual(reviewAfterScrub.progress, 0.5, accuracy: 0.001)

        h.captureStore.dispatch(.pauseReview)
        await h.drain()
        guard case .paused(_, _, let pausedReview, _) = h.captureStore.state else {
            return XCTFail("Expected .paused after pauseReview, got \(h.captureStore.state)")
        }
        XCTAssertFalse(pausedReview.isPlaying)

        h.captureStore.dispatch(.save(takeName: "", newSongName: "Midnight Riff"))
        await h.drain()

        guard case .saved(let savedTake) = h.captureStore.state else {
            return XCTFail("Expected .saved, got \(h.captureStore.state)")
        }
        XCTAssertEqual(savedTake.status, .transcoding)
        XCTAssertEqual(h.memStore.songs.value.values.first?.name, "Midnight Riff")
        XCTAssertEqual(h.transcodes.enqueued, [savedTake.id])
        XCTAssertEqual(h.playback.currentState, .idle)
        XCTAssertEqual(h.effectsBox.values, [.navigateToSong(songId: try XCTUnwrap(savedTake.songId))])
    }

    @MainActor
    func testStartWithoutPermissionRequestsMicrophoneAndDoesNotTouchEngine() async {
        let h = await CaptureTestHarness()
        defer { h.tearDown() }

        h.captureStore.dispatch(.start)
        await h.drain()

        XCTAssertEqual(h.effectsBox.values, [.requestMicrophonePermission])
        XCTAssertTrue(h.engine.calls.isEmpty)
        guard case .ready = h.captureStore.state else {
            return XCTFail("Expected .ready")
        }
    }

    @MainActor
    func testPermissionDeniedPermanentVsRetryAndSettingsAction() async {
        let h = await CaptureTestHarness()
        defer { h.tearDown() }

        h.captureStore.dispatch(.permissionResult(.permanentlyDenied))
        await h.drain()
        XCTAssertEqual(h.captureStore.state, .permissionDenied(type: .voice, songId: nil, permanent: true))

        h.captureStore.dispatch(.start)
        await h.drain()
        XCTAssertEqual(h.effectsBox.values, [.openAppSettings])

        h.effectsBox.clear()
        h.captureStore.dispatch(.reset)
        await h.drain()
        h.captureStore.dispatch(.permissionResult(.needsRationale))
        await h.drain()
        XCTAssertEqual(h.captureStore.state, .permissionDenied(type: .voice, songId: nil, permanent: false))

        h.captureStore.dispatch(.start)
        await h.drain()
        XCTAssertEqual(h.effectsBox.values, [.requestMicrophonePermission])

        await h.grantPermission()
        guard case .recording = h.captureStore.state else {
            return XCTFail("Expected .recording after granting permission from retry, got \(h.captureStore.state)")
        }
    }

    @MainActor
    func testLowStorageRefusesToStartBelow100MBAndResetRestoresReady() async {
        let h = await CaptureTestHarness()
        defer { h.tearDown() }

        await h.grantPermission()
        h.storage.freeBytesValue = 10 * 1024 * 1024 // 10 MB < 100 MB
        h.captureStore.dispatch(.start)
        await h.drain()

        guard case .lowStorage(let type, let songId, let freeBytes) = h.captureStore.state else {
            return XCTFail("Expected .lowStorage, got \(h.captureStore.state)")
        }
        XCTAssertEqual(type, .voice)
        XCTAssertNil(songId)
        XCTAssertEqual(freeBytes, 10 * 1024 * 1024)
        XCTAssertTrue(h.engine.calls.isEmpty)

        h.storage.freeBytesValue = 10 * 1024 * 1024 * 1024
        h.captureStore.dispatch(.reset)
        await h.drain()
        guard case .ready = h.captureStore.state else {
            return XCTFail("Expected .ready after reset")
        }
    }

    @MainActor
    func testInterruptionNeverAutoResumesAndAllowsExplicitResumeOrSave() async {
        let h = await CaptureTestHarness()
        defer { h.tearDown() }

        await h.grantPermission()
        h.captureStore.dispatch(.start)
        await h.drain()
        h.engine.simulateFrames(48_000)
        await h.drain()

        h.engine.interrupt(reason: .focusLossTransient)
        await h.drain()

        guard case .interrupted(_, let reason, let elapsedMs, let confirmDiscard) = h.captureStore.state else {
            return XCTFail("Expected .interrupted, got \(h.captureStore.state)")
        }
        XCTAssertEqual(reason, .focusLossTransient)
        XCTAssertEqual(elapsedMs, 1_000)
        XCTAssertFalse(confirmDiscard)
        XCTAssertFalse(h.engine.calls.contains("resume"))

        // Even after yielding multiple turns, CaptureStore MUST NOT auto-resume.
        for _ in 0..<5 { await Task.yield() }
        if case .interrupted = h.captureStore.state {} else {
            XCTFail("CaptureStore auto-resumed after interruption!")
        }
        XCTAssertFalse(h.engine.calls.contains("resume"))

        // Explicit user Resume transitions back to .recording.
        h.captureStore.dispatch(.resume)
        await h.drain()
        guard case .recording = h.captureStore.state else {
            return XCTFail("Expected .recording after explicit resume, got \(h.captureStore.state)")
        }
        XCTAssertTrue(h.engine.calls.contains("resume"))
    }

    @MainActor
    func testDiscardFlowZeroLengthVsConfirmationCancelAndConfirm() async {
        let h = await CaptureTestHarness()
        defer { h.tearDown() }

        await h.grantPermission()
        h.captureStore.dispatch(.start)
        await h.drain()

        // Zero-length recording discards immediately without confirmation.
        h.captureStore.dispatch(.requestDiscard)
        await h.drain()
        XCTAssertEqual(h.captureStore.state, .discarded(type: .voice, songId: nil))

        h.captureStore.dispatch(.reset)
        await h.drain()
        h.captureStore.dispatch(.start)
        await h.drain()
        h.engine.simulateFrames(48_000)
        await h.drain()

        h.captureStore.dispatch(.requestDiscard)
        await h.drain()
        guard case .paused(_, _, _, let confirm1) = h.captureStore.state else {
            return XCTFail("Expected .paused with confirmDiscard")
        }
        XCTAssertTrue(confirm1)

        h.captureStore.dispatch(.cancelDiscard)
        await h.drain()
        guard case .paused(_, _, _, let confirm2) = h.captureStore.state else {
            return XCTFail("Expected .paused after cancelDiscard")
        }
        XCTAssertFalse(confirm2)

        h.captureStore.dispatch(.requestDiscard)
        await h.drain()
        h.captureStore.dispatch(.confirmDiscard)
        await h.drain()
        XCTAssertEqual(h.captureStore.state, .discarded(type: .voice, songId: nil))
        XCTAssertTrue(h.engine.calls.contains("discard"))
        XCTAssertGreaterThanOrEqual(h.midi.resetCount, 1)
    }

    @MainActor
    func testNothingCapturedProducesFailedStateAndResetRecovers() async {
        let h = await CaptureTestHarness()
        defer { h.tearDown() }

        await h.grantPermission()
        h.captureStore.dispatch(.start)
        await h.drain()
        h.captureStore.dispatch(.save(takeName: "", newSongName: "Empty"))
        await h.drain()

        guard case .failed(let error, _, _) = h.captureStore.state else {
            return XCTFail("Expected .failed, got \(h.captureStore.state)")
        }
        XCTAssertEqual(error as? CaptureError, .nothingCaptured)
        XCTAssertTrue(h.memStore.songs.value.isEmpty)

        h.captureStore.dispatch(.reset)
        await h.drain()
        guard case .ready = h.captureStore.state else {
            return XCTFail("Expected .ready after reset")
        }
    }

    @MainActor
    func testPianoSamplerPreloadArmingAndMidiKeyDownUpGating() async {
        let h = await CaptureTestHarness()
        defer { h.tearDown() }

        XCTAssertEqual(h.piano.loadAsyncCallCount, 1)

        // Voice-only recording never touches piano sampler or records MIDI events.
        await h.grantPermission()
        h.captureStore.dispatch(.start)
        await h.drain()
        h.captureStore.dispatch(.keyDown(note: 60, velocity: 100, eventTimeNanos: 1))
        h.captureStore.dispatch(.keyUp(note: 60, eventTimeNanos: 2))
        await h.drain()
        XCTAssertEqual(h.piano.armCallCount, 0)
        XCTAssertTrue(h.piano.noteOnCalls.isEmpty)
        XCTAssertTrue(h.midi.events.isEmpty)

        // Reset and select Piano mode.
        h.captureStore.dispatch(.confirmDiscard)
        await h.drain()
        h.captureStore.dispatch(.reset)
        await h.drain()
        h.captureStore.dispatch(.selectType(.piano))
        await h.drain()
        XCTAssertGreaterThanOrEqual(h.piano.armCallCount, 1)
        XCTAssertEqual(h.piano.lastArmedMode, .piano)

        // In Ready state, piano keys trigger sampler playback WITHOUT recording MIDI events.
        h.captureStore.dispatch(.keyDown(note: 60, velocity: 80, eventTimeNanos: 10))
        h.captureStore.dispatch(.keyUp(note: 60, eventTimeNanos: 20))
        await h.drain()
        XCTAssertEqual(h.piano.noteOnCalls.count, 1)
        XCTAssertEqual(h.piano.noteOnCalls[0].note, 60)
        XCTAssertEqual(h.piano.noteOnCalls[0].velocity, 80)
        XCTAssertEqual(h.piano.noteOffCalls, [60])
        XCTAssertTrue(h.midi.events.isEmpty)

        // In Recording state, piano keys trigger sampler AND record MIDI events.
        h.captureStore.dispatch(.start)
        await h.drain()
        XCTAssertEqual(h.boundRecorder.takeIds.count, 1)
        h.captureStore.dispatch(.keyDown(note: 64, velocity: 90, eventTimeNanos: 30))
        h.captureStore.dispatch(.keyUp(note: 64, eventTimeNanos: 40))
        await h.drain()
        XCTAssertEqual(h.piano.noteOnCalls.count, 2)
        XCTAssertEqual(h.piano.noteOnCalls[1].note, 64)
        XCTAssertEqual(h.piano.noteOffCalls, [60, 64])
        XCTAssertEqual(h.midi.events.count, 2)

        // Switching back to Voice disarms piano and stops gating further key events.
        h.captureStore.dispatch(.selectType(.voice))
        await h.drain()
        XCTAssertGreaterThanOrEqual(h.piano.disarmCallCount, 1)
    }

    @MainActor
    func testTogglingPianoWhilePausedAndResumingBindsMidiTake() async {
        let h = await CaptureTestHarness()
        defer { h.tearDown() }

        await h.grantPermission()
        h.captureStore.dispatch(.start)
        await h.drain()
        guard case .recording(let session, _) = h.captureStore.state else {
            return XCTFail("Expected .recording")
        }
        XCTAssertTrue(h.boundRecorder.takeIds.isEmpty)

        h.captureStore.dispatch(.pause)
        await h.drain()
        h.captureStore.dispatch(.selectType(.voicePiano))
        await h.drain()
        XCTAssertTrue(h.boundRecorder.takeIds.contains(session.takeId))

        h.captureStore.dispatch(.resume)
        await h.drain()
        XCTAssertGreaterThanOrEqual(h.boundRecorder.takeIds.filter { $0 == session.takeId }.count, 1)
        h.captureStore.dispatch(.keyDown(note: 67, velocity: 95, eventTimeNanos: 50))
        h.captureStore.dispatch(.keyUp(note: 67, eventTimeNanos: 60))
        await h.drain()
        XCTAssertEqual(h.midi.events.count, 2)
    }

    @MainActor
    func testAutoStartPermissionGrantAndDenialRetry() async {
        let h = await CaptureTestHarness()
        defer { h.tearDown() }

        h.captureStore.bind(songId: nil, initialType: .voice, autoStart: true)
        h.captureStore.dispatch(.permissionResult(.unknown))
        await h.drain()
        XCTAssertEqual(h.effectsBox.values, [.requestMicrophonePermission])
        guard case .ready = h.captureStore.state else {
            return XCTFail("Expected .ready")
        }

        h.captureStore.dispatch(.permissionResult(.needsRationale))
        await h.drain()
        XCTAssertEqual(h.captureStore.state, .permissionDenied(type: .voice, songId: nil, permanent: false))
        XCTAssertTrue(h.engine.calls.isEmpty)

        h.effectsBox.clear()
        h.captureStore.dispatch(.start)
        await h.drain()
        XCTAssertEqual(h.effectsBox.values, [.requestMicrophonePermission])

        await h.grantPermission()
        guard case .recording(let session, _) = h.captureStore.state else {
            return XCTFail("Expected .recording after permission grant")
        }
        XCTAssertEqual(session.type, .voice)
    }

    @MainActor
    func testSavingLooseTakeEmitsFinishedAndAutoIncrementsName() async {
        let h = await CaptureTestHarness()
        defer { h.tearDown() }

        await h.grantPermission()
        h.captureStore.dispatch(.start)
        await h.drain()
        h.engine.simulateFrames(48_000 * 2)
        await h.drain()
        h.captureStore.dispatch(.save(takeName: "", newSongName: nil))
        await h.drain()

        guard case .saved(let take) = h.captureStore.state else {
            return XCTFail("Expected .saved")
        }
        XCTAssertNil(take.songId)
        XCTAssertEqual(take.name, "Voice take 1")
        XCTAssertTrue(h.effectsBox.values.contains(.finished))
    }

    @MainActor
    func testSavingIntoExistingSongAndStandaloneLyricsCleanup() async throws {
        let h = await CaptureTestHarness()
        defer { h.tearDown() }

        await h.captureStore.ensureStandaloneLyricsForCapture()
        let doc1 = try XCTUnwrap(h.captureStore.activeLyrics)
        XCTAssertNil(doc1.songId)
        XCTAssertEqual(doc1.name, "Lyric 1")

        // Closing while blank deletes empty standalone lyrics.
        await h.captureStore.finishStandaloneLyricsSession()
        let deleted = await h.lyrics.getDocumentById(doc1.id)
        XCTAssertNil(deleted)

        // Creating again and writing text persists standalone lyrics, then assigning to song merges it.
        await h.captureStore.ensureStandaloneLyricsForCapture()
        let doc2 = try XCTUnwrap(h.captureStore.activeLyrics)
        h.captureStore.editLyricsSection(sectionId: doc2.sections[0].id, text: "Midnight neon skyline")
        await h.captureStore.flushLyricsDrafts()

        let song = try await h.songs.create(name: "Existing").get()
        await h.captureStore.selectSongForCapture(song.id)
        await h.grantPermission()
        h.captureStore.dispatch(.start)
        await h.drain()
        h.engine.simulateFrames(48_000 * 3)
        await h.drain()
        h.captureStore.dispatch(.save(takeName: "Bridge idea", newSongName: nil))
        await h.drain()

        guard case .saved(let savedTake) = h.captureStore.state else {
            return XCTFail("Expected .saved")
        }
        XCTAssertEqual(savedTake.songId, song.id)
        XCTAssertEqual(savedTake.name, "Bridge idea")
        let songLyrics = await h.lyrics.observeDocument(songId: song.id).firstValue() ?? nil
        XCTAssertEqual(songLyrics?.sections.first?.bodyText, "Midnight neon skyline")
    }

    @MainActor
    func testFailedResumeStaysPausedAndEmitsMessage() async {
        let h = await CaptureTestHarness()
        defer { h.tearDown() }

        await h.grantPermission()
        h.captureStore.dispatch(.start)
        await h.drain()
        h.captureStore.dispatch(.pause)
        await h.drain()

        h.engine.failResumeWith = CaptureError.streamOpenFailed(detail: "resume failed")
        h.captureStore.dispatch(.resume)
        await h.drain()

        guard case .paused = h.captureStore.state else {
            return XCTFail("Expected .paused when resume fails")
        }
        let messages = h.effectsBox.values.compactMap { effect -> String? in
            if case .message(let text) = effect { return text }
            return nil
        }
        XCTAssertEqual(messages.count, 1)
        XCTAssertTrue(messages[0].contains("Couldn't resume"))
    }

    @MainActor
    func testEngineFailureDuringRecordingTransitionsToFailed() async {
        let h = await CaptureTestHarness()
        defer { h.tearDown() }

        await h.grantPermission()
        h.captureStore.dispatch(.start)
        await h.drain()
        h.engine.fail(error: .io(detail: "Disk full"))
        await h.drain()

        guard case .failed(let err, _, _) = h.captureStore.state else {
            return XCTFail("Expected .failed, got \(h.captureStore.state)")
        }
        XCTAssertEqual(err as? CaptureError, .io(detail: "Disk full"))
    }

    @MainActor
    func testPausedScrubbingAndAllStateProperties() async {
        let h = await CaptureTestHarness()
        defer { h.tearDown() }

        await h.grantPermission()
        h.captureStore.dispatch(.start)
        await h.drain()
        h.engine.simulateFrames(48_000 * 10)
        await h.drain()
        h.captureStore.dispatch(.pause)
        await h.drain()

        // Scrub while paused (before playReview) updates review position and clamps bounds.
        h.captureStore.dispatch(.scrub(0.25))
        await h.drain()
        guard case .paused(let session, let elapsed, let review, _) = h.captureStore.state else {
            return XCTFail("Expected .paused")
        }
        XCTAssertEqual(elapsed, 10_000)
        XCTAssertEqual(review.positionMs, 2_500)
        XCTAssertEqual(review.progress, 0.25, accuracy: 0.001)

        // Starting playReview resumes from scrubbed offset.
        h.captureStore.dispatch(.playReview)
        await h.drain()
        guard case .playing(_, let pos, _) = h.playback.currentState else {
            return XCTFail("Expected playback .playing")
        }
        XCTAssertEqual(pos, 2_500)

        // Verify Saving state properties and CaptureState equality directly.
        let saving = CaptureState.saving(session: session)
        XCTAssertTrue(saving.holdsOpenTake)
        XCTAssertFalse(saving.isIdle)
        XCTAssertEqual(saving.session?.takeId, session.takeId)
        XCTAssertEqual(saving.type, session.type)
        XCTAssertEqual(saving, CaptureState.saving(session: session))
    }

    @MainActor
    func testDiscreteStateIsolatesTenHzRecordingAndReviewTicks() async {
        let h = await CaptureTestHarness()
        defer { h.tearDown() }

        await h.grantPermission()
        h.captureStore.dispatch(.start)
        await h.drain()

        let initialDiscrete = h.captureStore.discreteState
        guard case .recording(_, let initialDiscreteElapsed) = initialDiscrete else {
            return XCTFail("Expected .recording discreteState")
        }
        XCTAssertEqual(initialDiscreteElapsed, 0)

        h.engine.simulateFrames(48_000 * 1)
        await h.drain()
        XCTAssertEqual(h.captureStore.liveElapsedMs, 1_000)
        XCTAssertEqual(h.captureStore.state.elapsedMs, 1_000)
        XCTAssertEqual(h.captureStore.discreteState, initialDiscrete)

        h.engine.simulateFrames(48_000 * 5)
        await h.drain()
        XCTAssertEqual(h.captureStore.liveElapsedMs, 5_000)
        XCTAssertEqual(h.captureStore.state.elapsedMs, 5_000)
        XCTAssertEqual(h.captureStore.discreteState, initialDiscrete)

        // Discrete transition (type toggle) updates discreteState.
        h.captureStore.dispatch(.selectType(.voicePiano))
        await h.drain()
        XCTAssertNotEqual(h.captureStore.discreteState, initialDiscrete)
        XCTAssertEqual(h.captureStore.discreteState.type, .voicePiano)

        h.captureStore.dispatch(.pause)
        await h.drain()
        let pausedDiscrete = h.captureStore.discreteState
        guard case .paused(_, let pausedElapsed, _, _) = pausedDiscrete else {
            return XCTFail("Expected .paused discreteState")
        }
        XCTAssertEqual(pausedElapsed, 5_000)

        // Start review playback: transitions discreteState from .paused to .reviewing.
        h.captureStore.dispatch(.playReview)
        await h.drain()
        let reviewingDiscrete = h.captureStore.discreteState
        XCTAssertNotEqual(reviewingDiscrete, pausedDiscrete)

        // Playback position ticks update liveReview & state, without mutating discreteState.
        h.playback.seekTo(positionMs: 1_200)
        await h.drain()
        XCTAssertEqual(h.captureStore.liveReview.positionMs, 1_200)
        XCTAssertEqual(h.captureStore.discreteState, reviewingDiscrete)

        h.playback.seekTo(positionMs: 3_400)
        await h.drain()
        XCTAssertEqual(h.captureStore.liveReview.positionMs, 3_400)
        XCTAssertEqual(h.captureStore.discreteState, reviewingDiscrete)

        // Confirm discard toggle is discrete and propagates to discreteState.
        h.captureStore.dispatch(.requestDiscard)
        await h.drain()
        XCTAssertTrue(h.captureStore.discreteState.confirmDiscard)
        h.captureStore.dispatch(.cancelDiscard)
        await h.drain()
        XCTAssertFalse(h.captureStore.discreteState.confirmDiscard)
    }
}
