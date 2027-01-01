import XCTest
@testable import SongPadData
import SongPadModel
import SongPadDataTesting

final class RepositoryIntegrationTests: XCTestCase {
    private var db: SongPadDatabase!
    private var clock: FakeClock!
    private var ids: SequentialIdGenerator!
    private var tempRoot: URL!
    private var fileStore: FileTakeFileStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        db = try SongPadDatabase.inMemory()
        clock = FakeClock(now: 10_000)
        ids = SequentialIdGenerator(prefix: "item")
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("songpad-repo-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        fileStore = FileTakeFileStore(rootURL: tempRoot)
    }

    override func tearDownWithError() throws {
        db = nil
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try super.tearDownWithError()
    }

    func testSongRepositoryCrudFiltersFavoriteRenameAndAdoptTake() async throws {
        let songs = SongRepositoryImpl(db: db, ids: ids, clock: clock)
        let takes = TakeRepositoryImpl(db: db, files: fileStore, ids: ids, clock: clock)

        let looseId = ids.newId()
        let loose = try await takes.commit(
            draft: TakeDraft(
                takeId: looseId,
                name: "Loose Riff",
                type: .voice,
                songId: nil,
                newSongName: nil,
                audio: CapturedAudio(takeId: looseId, relativePath: TakePaths.pcm(looseId), frames: 48_000, byteSize: 96_000, peaksPath: nil),
                midi: nil,
                qualityMode: .standard
            )
        ).get()

        let s1 = try await songs.create(name: "  Blue Hour  ", adoptTakeId: loose.id).get()
        XCTAssertEqual(s1.name, "Blue Hour")
        let adopted = await takes.getTake(takeId: loose.id)
        XCTAssertEqual(adopted?.songId, s1.id)

        clock.advance(by: 100)
        let s2 = try await songs.create(name: "Second Song", adoptTakeId: nil).get()
        try await songs.toggleFavorite(songId: s1.id).get()
        try await songs.setStatus(songId: s2.id, status: .archived).get()

        let allSongs = await songs.observeSongs(filter: .all).firstValue()
        XCTAssertEqual(allSongs?.map(\.id), [s1.id])
        XCTAssertEqual(allSongs?.first?.takeCount, 1)

        let favSongs = await songs.observeSongs(filter: .favorites).firstValue()
        XCTAssertEqual(favSongs?.map(\.id), [s1.id])

        let archivedSongs = await songs.observeSongs(filter: .archived).firstValue()
        XCTAssertEqual(archivedSongs?.map(\.id), [s2.id])

        let blankRename = await songs.rename(songId: s1.id, name: "   ")
        XCTAssertTrue(blankRename.domainErrorOrNull is DataError)

        let dupRename = await songs.rename(songId: s1.id, name: "second song")
        XCTAssertTrue(dupRename.domainErrorOrNull is DataError)

        try await songs.rename(songId: s1.id, name: "Golden Hour").get()
        let renamed = await songs.getSong(songId: s1.id)
        XCTAssertEqual(renamed?.name, "Golden Hour")
    }

    func testTakeRepositoryCommitTranscodeDuplicateAndRecoverOrphan() async throws {
        let songs = SongRepositoryImpl(db: db, ids: ids, clock: clock)
        let takes = TakeRepositoryImpl(db: db, files: fileStore, ids: ids, clock: clock)

        let takeId = ids.newId()
        _ = fileStore.takeDir(takeId: takeId)
        try Data(repeating: 0x01, count: 96_000).write(to: fileStore.fileURL(for: TakePaths.pcm(takeId)))
        try Data(repeating: 0x02, count: 64).write(to: fileStore.fileURL(for: TakePaths.peaks(takeId)))
        try Data(repeating: 0x03, count: 32).write(to: fileStore.fileURL(for: TakePaths.midi(takeId)))

        let draft = TakeDraft(
            takeId: takeId,
            name: "Voice + Piano take 1",
            type: .voicePiano,
            songId: nil,
            newSongName: "Studio Session",
            audio: CapturedAudio(takeId: takeId, relativePath: TakePaths.pcm(takeId), frames: 48_000, byteSize: 96_000, peaksPath: TakePaths.peaks(takeId)),
            midi: MidiAsset(id: ids.newId(), takeId: takeId, relativePath: TakePaths.midi(takeId), ppq: 480, byteSize: 32, eventCount: 4),
            qualityMode: .lossless
        )
        let committed = try await takes.commit(draft: draft).get()
        XCTAssertEqual(committed.status, .transcoding)
        XCTAssertNotNil(committed.songId)
        XCTAssertEqual(committed.midi?.eventCount, 4)

        try await takes.markTranscoded(
            takeId: committed.id,
            storedRelativePath: TakePaths.flac(committed.id),
            mimeType: AudioFormat.mimeFlac,
            byteSize: 40_000
        ).get()
        try Data(repeating: 0x04, count: 40_000).write(to: fileStore.fileURL(for: TakePaths.flac(committed.id)))

        let ready = await takes.getTake(takeId: committed.id)
        XCTAssertEqual(ready?.status, .ready)
        XCTAssertEqual(ready?.audio?.mimeType, AudioFormat.mimeFlac)

        let duplicated = try await takes.duplicate(takeId: committed.id).get()
        XCTAssertEqual(duplicated.name, "Voice + Piano take 1 (copy)")
        XCTAssertEqual(duplicated.songId, committed.songId)
        XCTAssertTrue(fileStore.exists(duplicated.audio!.relativePath))
        XCTAssertTrue(fileStore.exists(duplicated.midi!.relativePath))

        let nextVoice = await takes.nextDefaultName(type: .voice)
        XCTAssertEqual(nextVoice, "Voice take 1")

        // Orphan recovery: rowless directory with >= 1s .pcm.tmp
        let orphanId = ids.newId()
        _ = fileStore.takeDir(takeId: orphanId)
        try Data(repeating: 0x05, count: 96_000 * 2).write(to: fileStore.fileURL(for: TakePaths.pcmTmp(orphanId)))

        let orphans = await takes.findOrphaned()
        XCTAssertEqual(orphans.map(\.takeId), [orphanId])
        let recovered = try await takes.recoverOrphan(orphans[0], name: "Recovered take (Jan 1)").get()
        XCTAssertEqual(recovered.status, .transcoding)
        XCTAssertEqual(recovered.durationMs, 2_000)
        XCTAssertTrue(fileStore.exists(TakePaths.pcm(orphanId)))

        _ = try await songs.observeSongs(filter: .all).firstValue()
    }

    func testLyricsRepositoryWithFileLyricsDraftStoreOverlayFlushMoveAndAssignToSong() async throws {
        let draftStore = FileLyricsDraftStore(rootDir: tempRoot)
        let songs = SongRepositoryImpl(db: db, ids: ids, clock: clock, draftStore: draftStore)
        let lyrics = LyricsRepositoryImpl(db: db, ids: ids, clock: clock, draftStore: draftStore)

        let song = try await songs.create(name: "Draft Song", adoptTakeId: nil).get()
        let v1 = try await lyrics.insertSection(songId: song.id, tag: .verse, customLabel: nil, atIndex: 0).get()
        let c1 = try await lyrics.insertSection(songId: song.id, tag: .chorus, customLabel: nil, atIndex: 1).get()
        try await lyrics.updateSectionText(sectionId: v1.id, bodyText: "Saved verse one").get()
        try await lyrics.updateSectionText(sectionId: c1.id, bodyText: "Saved chorus").get()

        // Save in-memory + disk draft without flushing to SQLite yet.
        clock.advance(by: 50)
        lyrics.saveSectionDraft(sectionId: v1.id, bodyText: "Unsaved draft verse one")
        XCTAssertEqual(lyrics.getSectionDraft(sectionId: v1.id), "Unsaved draft verse one")

        // Both SongRepository.observeSong and LyricsRepository.observeDocument must overlay the draft.
        let detail = await songs.observeSong(songId: song.id).firstValue() ?? nil
        XCTAssertEqual(detail?.lyrics?.sections.first(where: { $0.id == v1.id })?.bodyText, "Unsaved draft verse one")

        let observedDoc = await lyrics.observeDocument(songId: song.id).firstValue() ?? nil
        XCTAssertEqual(observedDoc?.sections.first(where: { $0.id == v1.id })?.bodyText, "Unsaved draft verse one")

        // Move section must touch only sort_order/number and not overwrite pending draft or DB body.
        try await lyrics.moveSection(sectionId: c1.id, toIndex: 0).get()
        let afterMove = await lyrics.observeDocument(songId: song.id).firstValue() ?? nil
        XCTAssertEqual(afterMove?.sections.map(\.id), [c1.id, v1.id])
        XCTAssertEqual(afterMove?.sections[1].bodyText, "Unsaved draft verse one")

        // Flush drafts writes to SQLite and clears FileLyricsDraftStore.
        try await lyrics.flushDrafts().get()
        XCTAssertNil(lyrics.getSectionDraft(sectionId: v1.id))
        let freshLyricsRepo = LyricsRepositoryImpl(db: db, ids: ids, clock: clock, draftStore: InMemoryLyricsDraftStore())
        let persistedDoc = await freshLyricsRepo.observeDocument(songId: song.id).firstValue() ?? nil
        XCTAssertEqual(persistedDoc?.sections.first(where: { $0.id == v1.id })?.bodyText, "Unsaved draft verse one")

        // Standalone lyrics -> assign to song merges non-empty sections cleanly.
        let standalone = try await lyrics.createStandalone(name: nil).get()
        XCTAssertEqual(standalone.name, "Lyric 1")
        try await lyrics.updateSectionText(sectionId: standalone.sections[0].id, bodyText: "Standalone bridge").get()

        let unassigned = await lyrics.observeUnassigned().firstValue()
        XCTAssertEqual(unassigned?.map(\.id), [standalone.id])

        try await lyrics.assignToSong(documentId: standalone.id, songId: song.id).get()
        let merged = await lyrics.observeDocument(songId: song.id).firstValue() ?? nil
        XCTAssertEqual(merged?.sections.count, 3)
        XCTAssertEqual(merged?.sections.last?.bodyText, "Standalone bridge")
    }

    func testNoteRepositoryValidationAndCrud() async throws {
        let songs = SongRepositoryImpl(db: db, ids: ids, clock: clock)
        let notes = NoteRepositoryImpl(db: db, ids: ids, clock: clock)
        let song = try await songs.create(name: "Notes Song", adoptTakeId: nil).get()

        let emptyResult = await notes.create(draft: NoteDraft(songId: song.id, bodyText: "   "))
        XCTAssertTrue(emptyResult.domainErrorOrNull is DataError)

        let created = try await notes.create(draft: NoteDraft(songId: song.id, bodyText: "  Check @Chorus 1  ")).get()
        XCTAssertEqual(created.bodyText, "Check @Chorus 1")

        try await notes.update(noteId: created.id, bodyText: "Updated note").get()
        let list = await notes.observeForSong(songId: song.id).firstValue()
        XCTAssertEqual(list?.map(\.bodyText), ["Updated note"])

        try await notes.softDelete(noteId: created.id).get()
        let afterDelete = await notes.observeForSong(songId: song.id).firstValue()
        XCTAssertEqual(afterDelete, [])

        let preallocatedId = "note-preallocated-123"
        let preallocated = try await notes.create(
            draft: NoteDraft(id: preallocatedId, songId: song.id, bodyText: "With explicit ID")
        ).get()
        XCTAssertEqual(preallocated.id, preallocatedId)
        let persisted = await notes.observeForSong(songId: song.id).firstValue()
        XCTAssertEqual(persisted?.map(\.id), [preallocatedId])

        let fakeNotes = FakeNoteRepository()
        let fakeDefault = try await fakeNotes.create(
            draft: NoteDraft(songId: song.id, bodyText: "Fake generated ID")
        ).get()
        XCTAssertFalse(fakeDefault.id.isEmpty)

        let fakePreallocatedId = "fake-note-preallocated-456"
        let fakePreallocated = try await fakeNotes.create(
            draft: NoteDraft(id: fakePreallocatedId, songId: song.id, bodyText: "Fake explicit ID")
        ).get()
        XCTAssertEqual(fakePreallocated.id, fakePreallocatedId)
        let fakeList = await fakeNotes.observeForSong(songId: song.id).firstValue()
        XCTAssertEqual(fakeList?.map(\.id), [fakeDefault.id, fakePreallocatedId])
    }

    func testNudgeRepositoryRecordMarkReadSnapshotAndTargetExists() async throws {
        let songs = SongRepositoryImpl(db: db, ids: ids, clock: clock)
        let lyrics = LyricsRepositoryImpl(db: db, ids: ids, clock: clock)
        let takes = TakeRepositoryImpl(db: db, files: fileStore, ids: ids, clock: clock)
        let nudges = NudgeRepositoryImpl(db: db, ids: ids, clock: clock)

        let song = try await songs.create(name: "Unfinished", adoptTakeId: nil).get()
        _ = try await lyrics.insertSection(songId: song.id, tag: .verse, customLabel: nil, atIndex: 0).get()

        let looseId = ids.newId()
        _ = try await takes.commit(
            draft: TakeDraft(
                takeId: looseId,
                name: "Loose",
                type: .voice,
                songId: nil,
                newSongName: nil,
                audio: CapturedAudio(takeId: looseId, relativePath: TakePaths.pcm(looseId), frames: 48_000, byteSize: 96_000, peaksPath: nil),
                midi: nil,
                qualityMode: .standard
            )
        ).get()

        let snap = await nudges.snapshot()
        XCTAssertEqual(snap.ongoingSongsWithEmptySection.map(\.id), [song.id])
        XCTAssertEqual(snap.unassignedTakes.map(\.id), [looseId])
        XCTAssertTrue(await nudges.targetExists(songId: song.id, takeId: nil))
        XCTAssertFalse(await nudges.targetExists(songId: "missing", takeId: nil))

        let recorded = try await nudges.record(
            candidate: NudgeCandidate(kind: .userReminder, targetSongId: song.id, targetTakeId: nil, songName: song.name),
            title: "Revisit",
            body: ReminderCodec.encodeBody(dueAtMillis: clock.nowMillis() + 1_000, preset: .laterToday, message: "Finish verse")
        ).get()
        XCTAssertFalse(recorded.isRead)

        try await nudges.markRead(nudgeId: recorded.id).get()
        let history = await nudges.observeHistory().firstValue()
        XCTAssertEqual(history?.first?.isRead, true)
    }

    func testSearchEngineGlobalAndScopedStreams() async throws {
        let songs = SongRepositoryImpl(db: db, ids: ids, clock: clock)
        let search = SearchEngineImpl(db: db)

        let song = try await songs.create(name: "Aurora Echo", adoptTakeId: nil).get()
        let empty = await search.searchGlobal(query: "   ").firstValue()
        XCTAssertEqual(empty, .empty)

        let found = await search.searchGlobal(query: "aur").firstValue()
        XCTAssertEqual(found?.songs.map(\.songId), [song.id])

        let scopedMissing = await search.searchInSong(songId: "other", query: "aur").firstValue()
        XCTAssertEqual(scopedMissing, .empty)
    }

    func testExportSourceResolverDistinguishesLosslessAndCompressed() async throws {
        let takes = TakeRepositoryImpl(db: db, files: fileStore, ids: ids, clock: clock)
        let resolver = ExportSourceResolverImpl(db: db)

        let t1 = ids.newId()
        _ = try await takes.commit(
            draft: TakeDraft(
                takeId: t1,
                name: "Standard Take",
                type: .voice,
                songId: nil,
                newSongName: nil,
                audio: CapturedAudio(takeId: t1, relativePath: TakePaths.pcm(t1), frames: 48_000, byteSize: 96_000, peaksPath: nil),
                midi: nil,
                qualityMode: .standard
            )
        ).get()

        let rawSource = try await resolver.resolve(takeId: t1).get()
        XCTAssertTrue(rawSource.isLossless)

        try await takes.markTranscoded(
            takeId: t1,
            storedRelativePath: TakePaths.m4a(t1),
            mimeType: AudioFormat.mimeM4a,
            byteSize: 12_000
        ).get()
        let m4aSource = try await resolver.resolve(takeId: t1).get()
        XCTAssertFalse(m4aSource.isLossless)
        XCTAssertEqual(m4aSource.mimeType, AudioFormat.mimeM4a)
    }

    func testSettingsRepositoryPersistsAllPreferencesAndExactThemeStrings() async throws {
        let suiteName = "songpad.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let repo1 = SettingsRepositoryImpl(userDefaults: defaults)
        XCTAssertEqual(repo1.currentQualityMode, .standard)
        XCTAssertTrue(repo1.areNudgesEnabled)
        XCTAssertNil(repo1.currentThemeVariant)

        await repo1.setQualityMode(.lossless)
        await repo1.dismissFirstSaveDisclosure()
        await repo1.markExportDisclosureSeen()
        await repo1.setNudgesEnabled(false)
        await repo1.setLastNudgeAt(123_456)
        await repo1.setThemeVariant("MELODY_DARK")
        await repo1.markFirstTakeSaved()

        let repo2 = SettingsRepositoryImpl(userDefaults: defaults)
        XCTAssertEqual(repo2.currentQualityMode, .lossless)
        XCTAssertTrue(repo2.isFirstSaveDisclosureDismissed)
        XCTAssertTrue(repo2.isExportDisclosureSeen)
        XCTAssertFalse(repo2.areNudgesEnabled)
        XCTAssertEqual(repo2.currentLastNudgeAtMillis, 123_456)
        XCTAssertEqual(repo2.currentThemeVariant, "MELODY_DARK")
        XCTAssertTrue(repo2.hasSavedFirstTake)

        let streamTheme = await repo2.themeVariantStream.firstValue()
        XCTAssertEqual(streamTheme, "MELODY_DARK")
    }

    func testFileTakeFileStoreMarksBackupExclusionAndCommitsPcm() throws {
        for dirURL in [fileStore.takesRoot(), fileStore.tmpDir(), fileStore.exportsDir()] {
            let values = try dirURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
            XCTAssertEqual(values.isExcludedFromBackup, true, "Expected backup exclusion on \(dirURL.lastPathComponent)")
        }

        let takeId = "t-pcm"
        _ = fileStore.takeDir(takeId: takeId)
        let tmpURL = fileStore.fileURL(for: TakePaths.pcmTmp(takeId))
        try Data([1, 2, 3, 4]).write(to: tmpURL)
        XCTAssertTrue(fileStore.commitPcm(takeId: takeId))
        XCTAssertFalse(fileStore.exists(TakePaths.pcmTmp(takeId)))
        XCTAssertTrue(fileStore.exists(TakePaths.pcm(takeId)))
        XCTAssertEqual(fileStore.size(TakePaths.pcm(takeId)), 4)
    }
}
