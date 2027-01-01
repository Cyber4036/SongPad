import SongPadDataTesting
import SongPadModel
import XCTest
@testable import FeatureSong

private final class FakeNoteMicrophonePermissionService: MicrophonePermissionServicing, @unchecked Sendable {
    private let lock = NSLock()
    private var _status: PermissionState
    private var _nextRequestResult: PermissionState
    private var _requestCount = 0
    private var _openSettingsCount = 0

    init(status: PermissionState = .granted, nextRequestResult: PermissionState = .granted) {
        self._status = status
        self._nextRequestResult = nextRequestResult
    }

    var status: PermissionState {
        get { lock.lock(); defer { lock.unlock() }; return _status }
        set { lock.lock(); _status = newValue; lock.unlock() }
    }

    var nextRequestResult: PermissionState {
        get { lock.lock(); defer { lock.unlock() }; return _nextRequestResult }
        set { lock.lock(); _nextRequestResult = newValue; lock.unlock() }
    }

    var requestCount: Int {
        lock.lock(); defer { lock.unlock() }; return _requestCount
    }

    var openSettingsCount: Int {
        lock.lock(); defer { lock.unlock() }; return _openSettingsCount
    }

    func currentStatus() -> PermissionState {
        status
    }

    func requestPermission() async -> PermissionState {
        lock.lock()
        _requestCount += 1
        let result = _nextRequestResult
        _status = result
        lock.unlock()
        return result
    }

    @MainActor
    func openAppSettings() {
        lock.lock()
        _openSettingsCount += 1
        lock.unlock()
    }
}

private final class FailingCreateNoteRepository: NoteRepository, @unchecked Sendable {
    private let inner: any NoteRepository
    private let error: any DomainError

    init(inner: any NoteRepository, error: any DomainError = DataError.io(detail: "Disk full")) {
        self.inner = inner
        self.error = error
    }

    func observeForSong(songId: String) -> AsyncStream<[Note]> {
        inner.observeForSong(songId: songId)
    }

    func create(draft: NoteDraft) async -> Result<Note, DomainException> {
        domainFailure(error)
    }

    func update(noteId: String, bodyText: String) async -> Result<Void, DomainException> {
        await inner.update(noteId: noteId, bodyText: bodyText)
    }

    func softDelete(noteId: String) async -> Result<Void, DomainException> {
        await inner.softDelete(noteId: noteId)
    }
}

private final class DetailInvalidationCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var _count = 0

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return _count
    }

    func increment() {
        lock.lock()
        _count += 1
        lock.unlock()
    }
}

final class SongDetailStoreTests: XCTestCase {
    private struct TestEnv {
        let store = InMemoryStore()
        let songs: FakeSongRepository
        let takes: FakeTakeRepository
        let lyrics: FakeLyricsRepository
        let notes: FakeNoteRepository
        let nudges: FakeNudgeRepository
        let settings = FakeSettingsRepository()
        let playback = FakePlaybackController()
        let engine = FakeAudioRecorderEngine()
        let midi = FakeMidiCaptureEngine()
        let transcodes = FakeTranscodeScheduler()
        let storage = FakeStorageProbe()
        let permissions = FakeNoteMicrophonePermissionService(status: .granted, nextRequestResult: .granted)
        let tempDir: URL
        let fileStore: LocalTakeFileStore

        init() {
            self.songs = FakeSongRepository(store: store)
            self.takes = FakeTakeRepository(store: store)
            self.lyrics = FakeLyricsRepository(store: store)
            self.notes = FakeNoteRepository(store: store)
            self.nudges = FakeNudgeRepository(store: store)
            self.tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
                "SongDetailStoreTests-\(UUID().uuidString)",
                isDirectory: true
            )
            try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            self.fileStore = LocalTakeFileStore(rootURL: tempDir)
        }

        func cleanup() {
            try? FileManager.default.removeItem(at: tempDir)
        }

        @MainActor
        func makeDetailStore(
            autosaveDebounceMs: UInt64 = 30,
            customNotesRepo: (any NoteRepository)? = nil
        ) -> SongDetailStore {
            SongDetailStore(
                songs: songs,
                takes: takes,
                lyricsRepo: lyrics,
                notesRepo: customNotesRepo ?? notes,
                playback: playback,
                startRecording: StartRecordingUseCase(
                    engine: engine,
                    settings: settings,
                    ids: store.ids,
                    clock: store.clock,
                    storage: storage
                ),
                finalizeTake: FinalizeTakeUseCase(
                    engine: engine,
                    midi: midi,
                    takes: takes,
                    settings: settings,
                    transcodes: transcodes
                ),
                discardRecording: DiscardRecordingUseCase(engine: engine, midi: midi),
                nudges: nudges,
                clock: store.clock,
                fileStore: fileStore,
                ids: store.ids,
                permissionService: permissions,
                autosaveDebounceMs: autosaveDebounceMs
            )
        }

        func commitTake(songId: String?, name: String = "Take", type: TakeType = .voice) async throws -> Take {
            let draft = TakeDraft(
                takeId: store.ids.newId(),
                name: name,
                type: type,
                songId: songId,
                newSongName: nil,
                audio: CapturedAudio(takeId: "x", relativePath: TakePaths.pcm("x"), frames: 48_000 * 10, byteSize: AudioFormat.bytesForFrames(48_000 * 10), peaksPath: nil),
                midi: nil,
                qualityMode: .standard
            )
            return try await takes.commit(draft: draft).get()
        }
    }

    @MainActor
    func testTakesTabTranscodingIsImmediatelyPlayableFilterPillsAndDeleteStopsPlayback() async throws {
        let env = TestEnv()
        defer { env.cleanup() }
        let song = try await env.songs.create(name: "Song").get()
        let vm = env.makeDetailStore()
        vm.bind(id: song.id)
        try await waitUntil {
            if case .loaded(_, _, _, .empty, _, _, _, _, _, _, _) = vm.state { return true }
            return false
        }

        let take = try await env.commitTake(songId: song.id, name: "Verse idea")
        try await waitUntil {
            if case .loaded(_, _, _, .transcoding(_, _, let ids, _), _, _, _, _, _, _, _) = vm.state {
                return ids == [take.id]
            }
            return false
        }

        // Playable immediately while still transcoding (no spinner / unavailable state)
        vm.play(take)
        try await waitUntil {
            if case .loaded(_, _, _, .transcoding(_, _, _, let np), _, _, _, _, _, _, _) = vm.state {
                return np?.isPlaying == true
            }
            return false
        }

        try await env.takes.markTranscoded(takeId: take.id, storedRelativePath: TakePaths.m4a(take.id), mimeType: AudioFormat.mimeM4a, byteSize: 1_000).get()
        try await waitUntil {
            if case .loaded(_, _, _, .playing(_, _, let np), _, _, _, _, _, _, _) = vm.state {
                return np.take.id == take.id && np.isPlaying
            }
            return false
        }
        XCTAssertEqual(env.playback.played.last, .committedTake(takeId: take.id, relativePath: TakePaths.m4a(take.id), mimeType: AudioFormat.mimeM4a))

        vm.setTakeFilter(.piano)
        try await waitUntil {
            if case .loaded(_, _, _, .empty(let filter), _, _, _, _, _, _, _) = vm.state {
                return filter == .piano
            }
            return false
        }
        vm.setTakeFilter(.all)

        await vm.deleteTake(takeId: take.id)
        XCTAssertEqual(env.playback.currentState, .idle)
        try await waitUntil {
            if case .loaded(_, _, _, .empty, _, _, _, _, _, _, _) = vm.state { return true }
            return false
        }
    }

    @MainActor
    func testLyricsInsertRenumberAutosaveAndNotesMentionsValidation() async throws {
        let env = TestEnv()
        defer { env.cleanup() }
        let song = try await env.songs.create(name: "Song").get()
        let vm = env.makeDetailStore(autosaveDebounceMs: 20)
        vm.bind(id: song.id)
        try await waitUntil {
            if case .loaded(_, _, _, _, .empty, _, _, _, _, _, _) = vm.state { return true }
            return false
        }

        vm.beginInsertSection(atIndex: nil)
        if case .loaded(_, _, _, _, .sectionInserting, _, _, _, _, _, _) = vm.state {} else {
            return XCTFail("Expected .sectionInserting")
        }

        await vm.insertSection(tag: .verse)
        await vm.insertSection(tag: .chorus)
        await vm.insertSection(tag: .verse)

        let doc = await env.lyrics.observeDocument(songId: song.id).firstValue() ?? nil
        XCTAssertEqual(doc?.sections.sorted(by: { $0.sortOrder < $1.sortOrder }).map(\.displayLabel), ["Verse 1", "Chorus", "Verse 2"])

        let verse = doc!.sections[0]
        vm.editSection(sectionId: verse.id, text: "Under the streetlight")
        try await waitUntil {
            if case .loaded(_, _, _, _, .autosaved, _, _, _, _, _, _) = vm.state { return true }
            return false
        }

        vm.composeNote("   ")
        await vm.saveNote()
        if case .loaded(_, _, _, _, _, .invalidEmpty, _, _, _, _, _) = vm.state {} else {
            return XCTFail("Expected .invalidEmpty")
        }

        vm.composeNote("Try @Chorus louder")
        await vm.saveNote()
        guard case .loaded(_, _, let activity, _, _, .saved(let savedNotes), _, _, _, _, _) = vm.state else {
            return XCTFail("Expected .saved notes")
        }
        let savedNote = try XCTUnwrap(savedNotes.first)
        XCTAssertEqual(savedNote.bodyText, "Try @Chorus louder")
        XCTAssertEqual(savedNote.sectionRefId, doc?.sections.first(where: { $0.displayLabel == "Chorus" })?.id)
        XCTAssertEqual(activity.count, 2)

        // Editing text-only note preserves existing sectionRefId
        vm.composeNote(savedNote.bodyText, editingNoteId: savedNote.id)
        vm.updateDraftText("Actually try @Verse 1 instead")
        await vm.saveNote()
        guard case .loaded(_, _, _, _, _, .saved(let editedNotes), _, _, _, _, _) = vm.state else {
            return XCTFail("Expected .saved after edit")
        }
        XCTAssertEqual(editedNotes.first?.bodyText, "Actually try @Verse 1 instead")
        XCTAssertEqual(editedNotes.first?.sectionRefId, savedNote.sectionRefId)
    }

    @MainActor
    func testLyricsDraftPersistsImmediatelyAndFlushesOnNewStoreBind() async throws {
        let env = TestEnv()
        defer { env.cleanup() }
        let song = try await env.songs.create(name: "Draft Song").get()
        let vm = env.makeDetailStore(autosaveDebounceMs: 5_000)
        vm.bind(id: song.id)
        try await waitUntil {
            if case .loaded = vm.state { return true }
            return false
        }

        await vm.insertSection(tag: .verse)
        let doc = await env.lyrics.observeDocument(songId: song.id).firstValue() ?? nil
        let sectionId = try XCTUnwrap(doc?.sections.first?.id)

        // Edit without waiting for 5s debounce
        vm.editSection(sectionId: sectionId, text: "Caught in the rain")
        XCTAssertEqual(env.lyrics.getSectionDraft(sectionId: sectionId), "Caught in the rain")

        // New store simulates process restart and flushes draft on bind
        let restarted = env.makeDetailStore()
        restarted.bind(id: song.id)
        try await waitUntil {
            if case .loaded(_, _, _, _, .editing(let d, _), _, _, _, _, _, _) = restarted.state {
                return d.sections.first?.bodyText == "Caught in the rain" && env.lyrics.getSectionDraft(sectionId: sectionId) == nil
            }
            return false
        }
    }

    @MainActor
    func testNotesAttachImageAndRecordVoiceNote() async throws {
        let env = TestEnv()
        defer { env.cleanup() }
        let song = try await env.songs.create(name: "Song").get()
        let vm = env.makeDetailStore()
        vm.bind(id: song.id)
        try await waitUntil {
            if case .loaded = vm.state { return true }
            return false
        }

        // Photo data written and moved to notes/{noteId}/image.jpg on save
        vm.composeNote("Chord chart")
        vm.attachMediaData(Data([0xFF, 0xD8, 0xFF, 0xE0]))
        if case .loaded(_, _, _, _, _, .mediaAttached, _, _, _, _, _) = vm.state {} else {
            return XCTFail("Expected .mediaAttached")
        }
        await vm.saveNote()
        guard case .loaded(_, _, _, _, _, .saved(let photoNotes), _, _, _, _, _) = vm.state else {
            return XCTFail("Expected .saved")
        }
        let photoNote = try XCTUnwrap(photoNotes.first)
        XCTAssertTrue(env.fileStore.exists(TakePaths.noteImage(photoNote.id)))

        // Voice note recording
        vm.composeNote("Rough idea")
        await vm.beginVoiceNote()
        XCTAssertTrue(vm.recordingVoiceNote)
        if case .loaded(_, _, _, _, _, .voiceRecording, _, _, _, _, _) = vm.state {} else {
            return XCTFail("Expected .voiceRecording")
        }
        env.engine.simulateFrames(48_000 * 5)
        await vm.stopVoiceNote()
        XCTAssertFalse(vm.recordingVoiceNote)

        guard case .loaded(_, _, _, _, _, .saved(let allNotes), _, _, _, _, _) = vm.state else {
            return XCTFail("Expected .saved after voice note")
        }
        let voiceNote = try XCTUnwrap(allNotes.first(where: { $0.bodyText == "Rough idea" }))
        XCTAssertNotNil(voiceNote.voiceTakeId)

        // Cancelling voice note returns to composing with draft intact
        vm.composeNote("Discard me")
        await vm.beginVoiceNote()
        await vm.cancelVoiceNote()
        if case .loaded(_, _, _, _, _, .composing(_, let draft, _), _, _, _, _, _) = vm.state {
            XCTAssertEqual(draft, "Discard me")
        } else {
            XCTFail("Expected .composing after cancelVoiceNote")
        }
    }

    @MainActor
    func testTakeSelectionModeBatchDeletesAndTabSwitchExitsSelection() async throws {
        let env = TestEnv()
        defer { env.cleanup() }
        let song = try await env.songs.create(name: "Batch Song").get()
        let t1 = try await env.commitTake(songId: song.id, name: "Voice 1", type: .voice)
        let t2 = try await env.commitTake(songId: song.id, name: "Voice 2", type: .voice)
        let t3 = try await env.commitTake(songId: song.id, name: "Piano 1", type: .piano)
        let vm = env.makeDetailStore()
        vm.bind(id: song.id)
        try await waitUntil {
            if case .loaded(_, _, _, let ts, _, _, _, _, _, _, _) = vm.state {
                return ts.takesOrEmpty.count == 3
            }
            return false
        }

        vm.play(t2)
        try await waitUntil {
            if case .playing = env.playback.currentState { return true }
            return false
        }

        vm.enterTakeSelectionMode(initialTakeId: t1.id)
        if case .loaded(_, let tab, _, _, _, _, _, let selMode, let selected, _, _) = vm.state {
            XCTAssertEqual(tab, .takes)
            XCTAssertTrue(selMode)
            XCTAssertEqual(selected, [t1.id])
        } else {
            return XCTFail("Expected loaded state")
        }

        vm.selectAllVisibleTakes()
        if case .loaded(_, _, _, _, _, _, _, _, let selected, _, _) = vm.state {
            XCTAssertEqual(selected, [t1.id, t2.id, t3.id])
        }

        vm.selectAllVisibleTakes()
        if case .loaded(_, _, _, _, _, _, _, _, let selected, _, _) = vm.state {
            XCTAssertEqual(selected, [])
        }

        vm.toggleTakeSelection(t1.id)
        vm.toggleTakeSelection(t2.id)
        vm.requestDeleteSelectedTakes()
        await vm.confirmDeleteSelectedTakes()

        XCTAssertEqual(env.playback.currentState, .idle)
        let check1 = await env.takes.getTake(takeId: t1.id)
        let check2 = await env.takes.getTake(takeId: t2.id)
        let check3 = await env.takes.getTake(takeId: t3.id)
        XCTAssertNil(check1)
        XCTAssertNil(check2)
        XCTAssertNotNil(check3)

        // Tab switch exits selection mode cleanly
        vm.enterTakeSelectionMode(initialTakeId: t3.id)
        vm.selectTab(.home)
        if case .loaded(_, let tab, _, _, _, _, _, let selMode, _, _, _) = vm.state {
            XCTAssertEqual(tab, .home)
            XCTAssertFalse(selMode)
        }
    }

    @MainActor
    func testSongTransitionsMoveTakeRemindersAndDelete() async throws {
        let env = TestEnv()
        defer { env.cleanup() }
        let s1 = try await env.songs.create(name: "Song 1").get()
        let s2 = try await env.songs.create(name: "Song 2").get()
        let take = try await env.commitTake(songId: s1.id, name: "Take 1")
        let vm = env.makeDetailStore()
        vm.bind(id: s1.id)
        try await waitUntil {
            if case .loaded = vm.state { return true }
            return false
        }

        await vm.toggleFinished()
        var fetched = await env.songs.getSong(songId: s1.id)
        XCTAssertEqual(fetched?.status, .finished)

        await vm.toggleArchived()
        fetched = await env.songs.getSong(songId: s1.id)
        XCTAssertEqual(fetched?.status, .archived)

        await vm.setReminder(preset: .tomorrow)
        try await waitUntil {
            if case .loaded(_, _, _, _, _, _, _, _, _, let rem, _) = vm.state {
                return rem?.preset == .tomorrow
            }
            return false
        }
        await vm.clearReminder()
        try await waitUntil {
            if case .loaded(_, _, _, _, _, _, _, _, _, let rem, _) = vm.state {
                return rem == nil
            }
            return false
        }

        await vm.openMoveTakeDialog(take)
        guard case .moveTake(_, let candidates) = vm.dialog else {
            return XCTFail("Expected .moveTake dialog")
        }
        XCTAssertEqual(candidates.map(\.id), [s2.id])
        await vm.moveTake(takeId: take.id, targetSongId: s2.id)
        let moved = await env.takes.getTake(takeId: take.id)
        XCTAssertEqual(moved?.songId, s2.id)

        await vm.deleteSong()
        XCTAssertEqual(vm.didDeleteSongCount, 1)
        try await waitUntil { vm.state == .notFound }
    }

    func testCollapsedPianoPillLabelFormatsChordAndNotes() {
        let c4 = PlayedPianoNote(note: 60, label: "C4", startMs: 0, endMs: 500, velocity: 100, role: .harmony)
        let e4 = PlayedPianoNote(note: 64, label: "E4", startMs: 0, endMs: 500, velocity: 100, role: .harmony)
        let g4 = PlayedPianoNote(note: 67, label: "G4", startMs: 0, endMs: 500, velocity: 100, role: .harmony)
        let cluster = PianoNoteCluster(startMs: 0, endMs: 500, notes: [c4, e4, g4], chordName: "C maj")
        let timeline = PianoNoteTimeline(notes: [c4, e4, g4], clusters: [cluster], minKeyboardNote: 48, maxKeyboardNote: 71)
        let readout = timeline.activeReadoutAt(positionMs: 100)
        XCTAssertEqual(collapsedPianoPillLabel(timeline: timeline, positionMs: 100, readout: readout), "C maj · C4 E4 G4")
    }

    @MainActor
    func testPlaybackTicksDoNotInvalidateSongDetailStateAndDiscreteTransitionsDo() async throws {
        let env = TestEnv()
        defer { env.cleanup() }
        let song = try await env.songs.create(name: "Playback Song").get()
        let t1 = try await env.commitTake(songId: song.id, name: "Take 1", type: .voice)
        let t2 = try await env.commitTake(songId: song.id, name: "Take 2", type: .piano)
        let vm = env.makeDetailStore()
        vm.bind(id: song.id)
        try await waitUntil {
            if case .loaded(_, _, _, let ts, _, _, _, _, _, _, _) = vm.state {
                return ts.takesOrEmpty.count == 2
            }
            return false
        }

        XCTAssertTrue((vm.playbackController as AnyObject) === env.playback)

        vm.play(t1)
        try await waitUntil {
            if case .loaded(_, _, _, _, _, _, let np, _, _, _, _) = vm.state {
                return np?.take.id == t1.id && np?.isPlaying == true
            }
            return false
        }

        let invalidations = DetailInvalidationCounter()
        withObservationTracking {
            _ = vm.state
        } onChange: {
            invalidations.increment()
        }

        env.playback.seekTo(positionMs: 100)
        env.playback.seekTo(positionMs: 200)
        env.playback.seekTo(positionMs: 300)
        env.playback.seekTo(positionMs: 400)
        try await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(invalidations.count, 0)
        if case .playing(let source, let pos, _) = vm.playbackController.currentState {
            XCTAssertEqual(source.takeId, t1.id)
            XCTAssertEqual(pos, 400)
        } else {
            XCTFail("Expected playing state on playbackController")
        }

        env.playback.pause()
        try await waitUntil {
            if case .loaded(_, _, _, _, _, _, let np, _, _, _, _) = vm.state {
                return np?.isPlaying == false
            }
            return false
        }
        XCTAssertGreaterThanOrEqual(invalidations.count, 1)

        vm.play(t2)
        try await waitUntil {
            if case .loaded(_, _, _, _, _, _, let np, _, _, _, _) = vm.state {
                return np?.take.id == t2.id && np?.isPlaying == true
            }
            return false
        }

        vm.dismissPlayer()
        try await waitUntil {
            if case .loaded(_, _, _, _, _, _, let np, _, _, _, _) = vm.state {
                return np == nil
            }
            return false
        }
    }

    @MainActor
    func testVoiceNoteMicrophonePermissionGatingAndInvalidStateTransition() async throws {
        let env = TestEnv()
        defer { env.cleanup() }
        let song = try await env.songs.create(name: "Permission Song").get()

        // 1. Unknown -> denied: requests once, blocks engine, sets error + alert, converts .invalid -> .composing
        env.permissions.status = .unknown
        env.permissions.nextRequestResult = .denied
        let vm = env.makeDetailStore()
        vm.bind(id: song.id)
        try await waitUntil {
            if case .loaded = vm.state { return true }
            return false
        }

        vm.composeNote("   ")
        await vm.saveNote()
        if case .loaded(_, _, _, _, _, .invalidEmpty, _, _, _, _, _) = vm.state {} else {
            return XCTFail("Expected .invalidEmpty")
        }

        await vm.beginVoiceNote()
        XCTAssertEqual(env.permissions.requestCount, 1)
        XCTAssertFalse(vm.recordingVoiceNote)
        XCTAssertEqual(env.engine.currentState, .idle)
        XCTAssertEqual(vm.lastError as? CaptureError, .permissionDenied)
        XCTAssertTrue(vm.isMicrophonePermissionAlertPresented)
        XCTAssertEqual(vm.deniedVoiceNotePermission, .denied)
        if case .loaded(_, _, _, _, _, .composing(_, let draft, _), _, _, _, _, _) = vm.state {
            XCTAssertEqual(draft, "   ")
        } else {
            XCTFail("Expected .composing after beginVoiceNote from .invalidEmpty")
        }

        vm.openMicrophoneSettings()
        XCTAssertEqual(env.permissions.openSettingsCount, 1)
        XCTAssertFalse(vm.isMicrophonePermissionAlertPresented)
        XCTAssertNil(vm.deniedVoiceNotePermission)

        // 2. Permanently denied: does not re-request, blocks engine, surfaces alert
        env.permissions.status = .permanentlyDenied
        await vm.beginVoiceNote()
        XCTAssertEqual(env.permissions.requestCount, 1)
        XCTAssertFalse(vm.recordingVoiceNote)
        XCTAssertEqual(env.engine.currentState, .idle)
        XCTAssertTrue(vm.isMicrophonePermissionAlertPresented)
        XCTAssertEqual(vm.deniedVoiceNotePermission, .permanentlyDenied)
        vm.dismissVoiceNotePermissionAlert()
        XCTAssertFalse(vm.isMicrophonePermissionAlertPresented)

        // 3. Unknown -> granted from .invalidEmpty: requests permission and starts voice note recording
        env.permissions.status = .unknown
        env.permissions.nextRequestResult = .granted
        vm.composeNote("  ")
        await vm.saveNote()
        await vm.beginVoiceNote()
        XCTAssertEqual(env.permissions.requestCount, 2)
        XCTAssertTrue(vm.recordingVoiceNote)
        XCTAssertFalse(vm.isMicrophonePermissionAlertPresented)
        if case .loaded(_, _, _, _, _, .voiceRecording, _, _, _, _, _) = vm.state {} else {
            XCTFail("Expected .voiceRecording when permission granted from .invalidEmpty")
        }
        await vm.cancelVoiceNote()
    }

    @MainActor
    func testStagedPhotoNotePersistsCanonicalMediaUriAndCleansUpOnFailure() async throws {
        let env = TestEnv()
        defer { env.cleanup() }
        let song = try await env.songs.create(name: "Photo Song").get()
        let vm = env.makeDetailStore()
        vm.bind(id: song.id)
        try await waitUntil {
            if case .loaded = vm.state { return true }
            return false
        }

        vm.composeNote("Chord chart")
        vm.attachMediaData(Data([0xFF, 0xD8, 0xFF, 0xE0]))
        guard case .loaded(_, _, _, _, _, .mediaAttached(_, _, let stagedPath), _, _, _, _, _) = vm.state else {
            return XCTFail("Expected .mediaAttached")
        }
        XCTAssertTrue(stagedPath.hasPrefix("\(TakePaths.tmpDir)/"))
        XCTAssertTrue(env.fileStore.exists(stagedPath))

        await vm.saveNote()
        guard case .loaded(_, _, _, _, _, .saved(let savedNotes), _, _, _, _, _) = vm.state,
              let created = savedNotes.first else {
            return XCTFail("Expected saved photo note")
        }
        XCTAssertEqual(created.mediaUri, TakePaths.noteImage(created.id))
        XCTAssertFalse(created.mediaUri?.contains(TakePaths.tmpDir) == true)
        XCTAssertTrue(env.fileStore.exists(TakePaths.noteImage(created.id)))
        XCTAssertFalse(env.fileStore.exists(stagedPath))

        // Cleanup on repository create failure
        let failingRepo = FailingCreateNoteRepository(inner: env.notes)
        let failingVm = env.makeDetailStore(customNotesRepo: failingRepo)
        failingVm.bind(id: song.id)
        try await waitUntil {
            if case .loaded = failingVm.state { return true }
            return false
        }

        failingVm.composeNote("Will fail")
        failingVm.attachMediaData(Data([0xFF, 0xD8, 0xFF, 0xE0]))
        guard case .loaded(_, _, _, _, _, .mediaAttached(_, _, let failStagedPath), _, _, _, _, _) = failingVm.state else {
            return XCTFail("Expected .mediaAttached before failure")
        }
        XCTAssertTrue(env.fileStore.exists(failStagedPath))

        await failingVm.saveNote()
        XCTAssertFalse(env.fileStore.exists(failStagedPath))
        XCTAssertNotNil(failingVm.lastError)
        if case .loaded(_, _, _, _, _, .composing(_, let draft, let editingId), _, _, _, _, _) = failingVm.state {
            XCTAssertEqual(draft, "Will fail")
            XCTAssertNil(editingId)
        } else {
            XCTFail("Expected .composing with cleared media after failed create")
        }
    }
}

@MainActor
private func waitUntil(
    timeoutNs: UInt64 = 2_000_000_000,
    condition: () -> Bool
) async throws {
    let start = DispatchTime.now().uptimeNanoseconds
    while !condition() {
        if DispatchTime.now().uptimeNanoseconds - start > timeoutNs {
            XCTFail("Timed out waiting for SongDetailStore condition")
            return
        }
        try await Task.sleep(nanoseconds: 10_000_000)
    }
}
