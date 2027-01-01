import XCTest
@testable import SongPadModel
import SongPadDataTesting

final class UseCaseTests: XCTestCase {
    private var store: InMemoryStore!
    private var engine: FakeAudioRecorderEngine!
    private var midi: FakeMidiCaptureEngine!
    private var settings: FakeSettingsRepository!
    private var takes: FakeTakeRepository!
    private var songs: FakeSongRepository!
    private var lyrics: FakeLyricsRepository!
    private var transcodes: FakeTranscodeScheduler!
    private var storage: FakeStorageProbe!
    private var start: StartRecordingUseCase!
    private var finalize: FinalizeTakeUseCase!

    override func setUp() {
        super.setUp()
        store = InMemoryStore()
        engine = FakeAudioRecorderEngine()
        midi = FakeMidiCaptureEngine()
        settings = FakeSettingsRepository()
        takes = FakeTakeRepository(store: store)
        songs = FakeSongRepository(store: store)
        lyrics = FakeLyricsRepository(store: store)
        transcodes = FakeTranscodeScheduler()
        storage = FakeStorageProbe()
        start = StartRecordingUseCase(engine: engine, settings: settings, ids: store.ids, clock: store.clock, storage: storage)
        finalize = FinalizeTakeUseCase(engine: engine, midi: midi, takes: takes, settings: settings, transcodes: transcodes)
    }

    func testVerticalSliceRecordSaveIntoNewSongTakeObservableAndTranscodeEnqueued() async throws {
        let session = try await start.invoke(type: .voice, songId: nil).get()
        XCTAssertEqual(session.qualityMode, .standard)
        engine.simulateFrames(48_000 * 15)

        let take = try await finalize.invoke(session: session, takeName: "", newSongName: "Midnight Riff").get()
        XCTAssertEqual(take.name, "Voice take 1")
        XCTAssertEqual(take.status, .transcoding)
        XCTAssertEqual(take.durationMs, 15_000)
        XCTAssertNotNil(take.songId)
        XCTAssertEqual(store.songs.value.values.first?.name, "Midnight Riff")
        XCTAssertEqual(transcodes.enqueued, [take.id])
        XCTAssertTrue(settings.firstTakeSaved)
        XCTAssertEqual(midi.resetCount, 1)

        let observed = await takes.observeForSong(songId: take.songId!).firstValue()
        XCTAssertEqual(observed?.map(\.id), [take.id])
    }

    func testUnnamedTakesAutoIncrementPerTakeType() async throws {
        let s1 = try await start.invoke(type: .voice, songId: nil).get()
        engine.simulateFrames(48_000 * 2)
        let t1 = try await finalize.invoke(session: s1, takeName: "", newSongName: nil).get()
        XCTAssertEqual(t1.name, "Voice take 1")

        let s2 = try await start.invoke(type: .voice, songId: nil).get()
        engine.simulateFrames(48_000 * 2)
        let t2 = try await finalize.invoke(session: s2, takeName: "", newSongName: nil).get()
        XCTAssertEqual(t2.name, "Voice take 2")

        let s3 = try await start.invoke(type: .piano, songId: nil).get()
        engine.simulateFrames(48_000 * 2)
        let t3 = try await finalize.invoke(session: s3, takeName: "", newSongName: nil).get()
        XCTAssertEqual(t3.name, "Piano take 1")
    }

    func testStandaloneLyricsAutoIncrementAndCanBeAssignedToNewOrExistingSong() async throws {
        let doc1 = try await lyrics.createStandalone().get()
        let doc2 = try await lyrics.createStandalone().get()
        XCTAssertEqual(doc1.name, "Lyric 1")
        XCTAssertEqual(doc2.name, "Lyric 2")
        XCTAssertTrue(doc1.isUnassigned)

        try await lyrics.updateSectionText(sectionId: doc1.sections[0].id, bodyText: "First standalone verse").get()
        try await lyrics.updateSectionText(sectionId: doc2.sections[0].id, bodyText: "Second standalone chorus").get()

        let newSong = try await CreateSongFromLyricsUseCase(songs: songs, lyrics: lyrics)
            .invoke(name: "Neon Skyline", documentId: doc1.id)
            .get()
        let fetchedDoc1 = await lyrics.getDocumentById(doc1.id)
        XCTAssertEqual(fetchedDoc1?.songId, newSong.id)

        try await AssignLyricsToSongUseCase(lyrics: lyrics, songs: songs)
            .invoke(documentId: doc2.id, songId: newSong.id)
            .get()
        let merged = await lyrics.getDocumentById(doc1.id)
        XCTAssertEqual(merged?.sections.map(\.bodyText), ["First standalone verse", "Second standalone chorus"])
    }

    func testQualityModeIsSnapshottedAtStartNewRecordingsOnly() async throws {
        await settings.setQualityMode(.lossless)
        let session = try await start.invoke(type: .voice, songId: nil).get()
        await settings.setQualityMode(.standard)
        XCTAssertEqual(session.qualityMode, .lossless)
    }

    func testLowStorageRefusesToStartWithTypedError() async {
        storage.freeBytesValue = 50 * 1024 * 1024
        let result = await start.invoke(type: .voice, songId: nil)
        guard case .lowStorage = result.domainErrorOrNull as? CaptureError else {
            return XCTFail("Expected CaptureError.lowStorage")
        }
        XCTAssertTrue(engine.calls.isEmpty)
    }

    func testEngineFailurePropagatesAsTypedError() async {
        engine.failStartWith = CaptureError.audioFocusNotGranted
        let result = await start.invoke(type: .voice, songId: nil)
        XCTAssertEqual(result.domainErrorOrNull as? CaptureError, .audioFocusNotGranted)
    }

    func testEmptyCaptureIsRejectedAndNothingIsCommitted() async throws {
        let session = try await start.invoke(type: .voice, songId: nil).get()
        let result = await finalize.invoke(session: session, takeName: "x", newSongName: nil)
        XCTAssertEqual(result.domainErrorOrNull as? CaptureError, .nothingCaptured)
        XCTAssertTrue(store.takes.value.isEmpty)
        XCTAssertTrue(transcodes.enqueued.isEmpty)
    }

    func testVoicePlusPianoCommitsOneTakeWithMidiSidecar() async throws {
        let session = try await start.invoke(type: .voicePiano, songId: nil).get()
        engine.simulateFrames(48_000 * 5)
        midi.onKeyDown(note: 60, velocity: 100, eventTimeNanos: 500_000_000)
        midi.onKeyUp(note: 60, eventTimeNanos: 900_000_000)
        let take = try await finalize.invoke(session: session, takeName: "", newSongName: nil).get()
        XCTAssertEqual(take.type, .voicePiano)
        XCTAssertEqual(take.name, "Voice + Piano take 1")
        XCTAssertNotNil(take.midi)
        XCTAssertEqual(take.midi?.eventCount, 2)
        XCTAssertEqual(store.takes.value.count, 1)
        XCTAssertTrue(take.isUnassigned)
    }

    func testUnassignedTakeCanBeAdoptedByNewSongOrAssignedToExistingOne() async throws {
        let session = try await start.invoke(type: .voice, songId: nil).get()
        engine.simulateFrames(48_000)
        let take = try await finalize.invoke(session: session, takeName: "Riff", newSongName: nil).get()
        XCTAssertTrue(take.isUnassigned)

        let song = try await CreateSongFromTakeUseCase(songs: songs).invoke(name: "  New Song ", takeId: take.id).get()
        let fetchedAfterCreate = await takes.getTake(takeId: take.id)
        XCTAssertEqual(fetchedAfterCreate?.songId, song.id)

        let other = try await songs.create(name: "Other").get()
        try await AssignTakeToSongUseCase(takes: takes, songs: songs).invoke(takeId: take.id, songId: other.id).get()
        let fetchedAfterAssign = await takes.getTake(takeId: take.id)
        XCTAssertEqual(fetchedAfterAssign?.songId, other.id)

        let blankErr = await CreateSongFromTakeUseCase(songs: songs).invoke(name: "   ", takeId: nil).domainErrorOrNull as? DataError
        guard case .invalidInput = blankErr else {
            return XCTFail("Expected DataError.invalidInput")
        }

        let dupErr = await CreateSongFromTakeUseCase(songs: songs).invoke(name: "new song", takeId: nil).domainErrorOrNull as? DataError
        guard case .invalidInput(let msg) = dupErr else {
            return XCTFail("Expected duplicate DataError.invalidInput")
        }
        XCTAssertTrue(msg.contains("already exists"))

        let missingErr = await AssignTakeToSongUseCase(takes: takes, songs: songs).invoke(takeId: take.id, songId: "nope").domainErrorOrNull as? DataError
        guard case .notFound = missingErr else {
            return XCTFail("Expected DataError.notFound")
        }
    }

    func testDiscardTearsDownEngineAndMidi() async throws {
        _ = try await start.invoke(type: .piano, songId: nil).get()
        midi.onKeyDown(note: 64, velocity: 90, eventTimeNanos: 1)
        try await DiscardRecordingUseCase(engine: engine, midi: midi).invoke().get()
        XCTAssertEqual(engine.calls.last, "discard")
        XCTAssertTrue(midi.events.isEmpty)
    }

    func testRecoverTakeKeepAndDiscard() async throws {
        let orphan = OrphanedTake(
            takeId: "orphan-1",
            relativePcmTmpPath: TakePaths.pcmTmp("orphan-1"),
            byteSize: 96 * 2_000,
            hasDbRow: false,
            hasEventsLog: false,
            songId: nil
        )
        takes.orphans = [orphan]
        let recover = RecoverTakeUseCase(takes: takes, transcodes: transcodes, clock: store.clock)
        let recovered = try await recover.keep(orphan).get()
        XCTAssertTrue(recovered.name.hasPrefix("Recovered take ("))
        XCTAssertEqual(transcodes.enqueued, ["orphan-1"])

        let orphan2 = OrphanedTake(
            takeId: "orphan-2",
            relativePcmTmpPath: TakePaths.pcmTmp("orphan-2"),
            byteSize: 96 * 2_000,
            hasDbRow: false,
            hasEventsLog: false,
            songId: nil
        )
        takes.orphans = [orphan2]
        try await recover.discard(orphan2).get()
        XCTAssertEqual(takes.hardDeleted, ["orphan-2"])
    }

    func testSoftDeletedTakesDisappearFromReactiveQueries() async throws {
        let session = try await start.invoke(type: .voice, songId: nil).get()
        engine.simulateFrames(48_000)
        let take = try await finalize.invoke(session: session, takeName: "Riff", newSongName: nil).get()
        try await takes.softDelete(takeId: take.id).get()
        let unassigned = await takes.observeUnassigned().firstValue()
        XCTAssertEqual(unassigned, [])
    }
}
