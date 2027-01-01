import XCTest
@testable import SongPadData
import SongPadModel
import SongPadDataTesting

final class SongPadDatabaseTests: XCTestCase {
    private var db: SongPadDatabase!
    private var clock: FakeClock!
    private var ids: SequentialIdGenerator!

    override func setUpWithError() throws {
        try super.setUpWithError()
        db = try SongPadDatabase.inMemory()
        clock = FakeClock(now: 1_000)
        ids = SequentialIdGenerator(prefix: "id")
    }

    override func tearDownWithError() throws {
        db = nil
        try super.tearDownWithError()
    }

    func testSchemaV2CreatesAllEightTablesIndexesTriggersAndEnablesForeignKeys() throws {
        XCTAssertTrue(try db.rawForeignKeysEnabled())

        let tables = Set(try db.rawTableNames())
        for expected in ["song", "take", "audio_asset", "midi_asset", "lyrics_document", "section", "note", "nudge", "search_index"] {
            XCTAssertTrue(tables.contains(expected), "Missing table \(expected)")
        }

        let triggers = Set(try db.rawTriggerNames())
        let expectedTriggers = [
            "song_ai", "song_au", "song_ad",
            "section_ai", "section_au", "section_ad",
            "note_ai", "note_au", "note_ad",
            "take_ai", "take_au", "take_ad",
        ]
        for trigger in expectedTriggers {
            XCTAssertTrue(triggers.contains(trigger), "Missing trigger \(trigger)")
        }

        let lyricsCols = Set(try db.rawColumnNames(table: "lyrics_document"))
        XCTAssertTrue(lyricsCols.contains("name"))
        XCTAssertTrue(lyricsCols.contains("song_id"))

        let takeIndexes = Set(try db.rawIndexNames(table: "take"))
        XCTAssertTrue(takeIndexes.contains("index_take_song_id"))
        XCTAssertTrue(takeIndexes.contains("index_take_status"))
        XCTAssertTrue(takeIndexes.contains("index_take_updated_at"))
        XCTAssertTrue(takeIndexes.contains("index_take_sync_state"))
    }

    func testMigration1To2PreservesDataAllowsNullableSongIdAndRebuildsSearchIndex() throws {
        let v1 = try SongPadDatabase.inMemoryAtV1()
        let v1Cols = Set(try v1.rawColumnNames(table: "lyrics_document"))
        XCTAssertFalse(v1Cols.contains("name"))

        try v1.executeRawSQL("""
            INSERT INTO song(id, name, status, is_favorite, created_at, updated_at, deleted, deleted_at, sync_state, revision)
            VALUES ('s1', 'Neon Skyline', 'ONGOING', 0, 100, 100, 0, NULL, 'LOCAL_ONLY', 1);
            INSERT INTO lyrics_document(id, song_id, created_at, updated_at, deleted, deleted_at, sync_state, revision)
            VALUES ('d1', 's1', 100, 100, 0, NULL, 'LOCAL_ONLY', 1);
            INSERT INTO section(id, document_id, tag, custom_label, number, body_text, sort_order, created_at, updated_at, deleted, deleted_at, sync_state, revision)
            VALUES ('sec1', 'd1', 'CHORUS', NULL, 1, 'chasing headlights on the coast', 0, 100, 100, 0, NULL, 'LOCAL_ONLY', 1);
            """)

        try v1.migrateToLatest()

        let v2Cols = Set(try v1.rawColumnNames(table: "lyrics_document"))
        XCTAssertTrue(v2Cols.contains("name"))
        let migratedName = try v1.queryString("SELECT name FROM lyrics_document WHERE id = 'd1'")
        XCTAssertEqual(migratedName, "")

        // Standalone lyrics_document (song_id = NULL) must now succeed.
        try v1.executeRawSQL("""
            INSERT INTO lyrics_document(id, song_id, name, created_at, updated_at, deleted, deleted_at, sync_state, revision)
            VALUES ('d2', NULL, 'Standalone Lyric', 200, 200, 0, NULL, 'LOCAL_ONLY', 1);
            """)
        XCTAssertEqual(try v1.queryInt("SELECT COUNT(*) FROM lyrics_document WHERE song_id IS NULL"), 1)

        // FTS5 index rebuilt during Migration1To2.
        let songHits = try v1.rawSearchRows(query: "neon")
        XCTAssertEqual(songHits.map(\.entityId), ["s1"])
        let lyricHits = try v1.rawSearchRows(query: "headlights")
        XCTAssertEqual(lyricHits.map(\.entityId), ["sec1"])
        XCTAssertEqual(lyricHits.first?.searchTitle, "Chorus 1")
    }

    func testAll12TriggersKeepSearchIndexSynchronizedAcrossInsertUpdateSoftDeleteHardDelete() async throws {
        let songs = SongRepositoryImpl(db: db, ids: ids, clock: clock)
        let lyrics = LyricsRepositoryImpl(db: db, ids: ids, clock: clock)
        let notes = NoteRepositoryImpl(db: db, ids: ids, clock: clock)
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("songpad-db-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }
        let fileStore = FileTakeFileStore(rootURL: tempRoot)
        let takes = TakeRepositoryImpl(db: db, files: fileStore, ids: ids, clock: clock)

        // 1. Song ai / au / ad
        let song = try await songs.create(name: "Midnight Riff", adoptTakeId: nil).get()
        XCTAssertEqual(try db.rawSearchRows(query: "midn").map(\.entityType), ["song"])

        try await songs.rename(songId: song.id, name: "Morning Riff").get()
        XCTAssertTrue(try db.rawSearchRows(query: "midn").isEmpty)
        XCTAssertEqual(try db.rawSearchRows(query: "morn").first?.searchTitle, "Morning Riff")

        try await songs.softDelete(songId: song.id).get()
        XCTAssertTrue(try db.rawSearchRows(query: "morn").isEmpty)

        // Re-create active song for child entity trigger checks
        let activeSong = try await songs.create(name: "Harbor Lights", adoptTakeId: nil).get()

        // 2. Section ai / au / ad
        let sec = try await lyrics.insertSection(songId: activeSong.id, tag: .preChorus, customLabel: nil, atIndex: 0).get()
        try await lyrics.updateSectionText(sectionId: sec.id, bodyText: "hold the line under neon light").get()
        let secHits = try db.rawSearchRows(query: "neon")
        XCTAssertEqual(secHits.count, 1)
        XCTAssertEqual(secHits[0].entityType, "section")
        XCTAssertEqual(secHits[0].searchTitle, "Pre-Chorus")
        XCTAssertTrue(secHits[0].snippetText.contains("<b>neon</b>"))

        try await lyrics.deleteSection(sectionId: sec.id).get()
        XCTAssertTrue(try db.rawSearchRows(query: "neon").isEmpty)

        // 3. Note ai / au / ad
        let note = try await notes.create(draft: NoteDraft(songId: activeSong.id, bodyText: "double track acoustic shimmer")).get()
        XCTAssertEqual(try db.rawSearchRows(query: "shimm").map(\.entityId), [note.id])
        try await notes.update(noteId: note.id, bodyText: "single track baritone echo").get()
        XCTAssertTrue(try db.rawSearchRows(query: "shimm").isEmpty)
        XCTAssertEqual(try db.rawSearchRows(query: "baritone").map(\.entityId), [note.id])
        try await notes.softDelete(noteId: note.id).get()
        XCTAssertTrue(try db.rawSearchRows(query: "baritone").isEmpty)

        // 4. Take ai / au / ad
        let takeId = ids.newId()
        let draft = TakeDraft(
            takeId: takeId,
            name: "Velvet Bridge Take",
            type: .voice,
            songId: activeSong.id,
            newSongName: nil,
            audio: CapturedAudio(takeId: takeId, relativePath: TakePaths.pcm(takeId), frames: 48_000, byteSize: 96_000, peaksPath: nil),
            midi: nil,
            qualityMode: .standard
        )
        let take = try await takes.commit(draft: draft).get()
        XCTAssertEqual(try db.rawSearchRows(query: "velv").map(\.entityType), ["take"])
        try await takes.rename(takeId: take.id, name: "Copper Bridge Take").get()
        XCTAssertTrue(try db.rawSearchRows(query: "velv").isEmpty)
        XCTAssertEqual(try db.rawSearchRows(query: "copp").map(\.entityId), [take.id])
        try db.rawHardDeleteTake(id: take.id)
        XCTAssertTrue(try db.rawSearchRows(query: "copp").isEmpty)
    }

    func testSectionCustomLabelsAndSongScopedFiltering() async throws {
        let songs = SongRepositoryImpl(db: db, ids: ids, clock: clock)
        let lyrics = LyricsRepositoryImpl(db: db, ids: ids, clock: clock)

        let s1 = try await songs.create(name: "Song One", adoptTakeId: nil).get()
        let s2 = try await songs.create(name: "Song Two", adoptTakeId: nil).get()

        let c1 = try await lyrics.insertSection(songId: s1.id, tag: .custom, customLabel: "Refrain", atIndex: 0).get()
        let c2 = try await lyrics.insertSection(songId: s2.id, tag: .custom, customLabel: "", atIndex: 0).get()
        try await lyrics.updateSectionText(sectionId: c1.id, bodyText: "golden starlight").get()
        try await lyrics.updateSectionText(sectionId: c2.id, bodyText: "silver starlight").get()

        let globalHits = try db.rawSearchRows(query: "star")
        XCTAssertEqual(globalHits.count, 2)
        XCTAssertEqual(globalHits.first(where: { $0.entityId == c1.id })?.searchTitle, "Refrain")
        XCTAssertEqual(globalHits.first(where: { $0.entityId == c2.id })?.searchTitle, "Custom")

        let scopedHits = try db.rawSearchRows(query: "star", songId: s1.id)
        XCTAssertEqual(scopedHits.map(\.entityId), [c1.id])
    }

    func testBm25RanksTitleMatchesAboveContentMatches() async throws {
        let songs = SongRepositoryImpl(db: db, ids: ids, clock: clock)
        let notes = NoteRepositoryImpl(db: db, ids: ids, clock: clock)

        let song = try await songs.create(name: "Rain", adoptTakeId: nil).get()
        _ = try await notes.create(
            draft: NoteDraft(
                songId: song.id,
                bodyText: "a note that mentions rain once among many other unrelated words here"
            )
        ).get()

        let rows = try db.rawSearchRows(query: "rain")
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.first?.entityType, "song")
        XCTAssertLessThan(rows[0].rank, rows[1].rank) // SQLite bm25 is negative; lower is better
    }

    func testCascadesAndSetNullFollowForeignKeySchema() async throws {
        let songs = SongRepositoryImpl(db: db, ids: ids, clock: clock)
        let notes = NoteRepositoryImpl(db: db, ids: ids, clock: clock)
        let nudges = NudgeRepositoryImpl(db: db, ids: ids, clock: clock)
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("songpad-fk-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }
        let takes = TakeRepositoryImpl(db: db, files: FileTakeFileStore(rootURL: tempRoot), ids: ids, clock: clock)

        let song = try await songs.create(name: "Cascade Song", adoptTakeId: nil).get()
        let takeId = ids.newId()
        let take = try await takes.commit(
            draft: TakeDraft(
                takeId: takeId,
                name: "Cascade Take",
                type: .voice,
                songId: song.id,
                newSongName: nil,
                audio: CapturedAudio(takeId: takeId, relativePath: TakePaths.pcm(takeId), frames: 48_000, byteSize: 96_000, peaksPath: nil),
                midi: nil,
                qualityMode: .standard
            )
        ).get()
        let note = try await notes.create(
            draft: NoteDraft(songId: song.id, bodyText: "cascade note body", voiceTakeId: take.id)
        ).get()
        let nudge = try await nudges.record(
            candidate: NudgeCandidate(kind: .userReminder, targetSongId: song.id, targetTakeId: nil, songName: song.name),
            title: "Reminder",
            body: "Check mix"
        ).get()

        // Hard-delete take -> audio_asset cascades, note.voice_take_id becomes NULL.
        try db.rawHardDeleteTake(id: take.id)
        XCTAssertEqual(try db.queryInt("SELECT COUNT(*) FROM audio_asset WHERE take_id = '\(take.id)'"), 0)
        XCTAssertNil(try db.queryString("SELECT voice_take_id FROM note WHERE id = '\(note.id)'"))

        // Hard-delete song -> note cascades, nudge.target_song_id becomes NULL, search_index cleaned.
        try db.rawHardDeleteSong(id: song.id)
        XCTAssertFalse(try db.rawNoteExistsIncludingDeleted(id: note.id))
        XCTAssertNil(try db.queryString("SELECT target_song_id FROM nudge WHERE id = '\(nudge.id)'"))
        XCTAssertTrue(try db.rawSearchRows(query: "cascade").isEmpty)
    }

    func testFtsQueryBuilderNeutralizesSyntaxAndRespectsTokenCap() {
        XCTAssertEqual(FtsQueryBuilder.build("midnight ri"), "\"midnight\" \"ri\"*")
        XCTAssertEqual(FtsQueryBuilder.build("chorus"), "\"chorus\"*")
        XCTAssertEqual(FtsQueryBuilder.build("a OR b"), "\"a\" \"OR\" \"b\"*")
        XCTAssertEqual(FtsQueryBuilder.build("NEAR(x y)"), "\"NEAR\" \"x\" \"y\"*")
        XCTAssertEqual(FtsQueryBuilder.build("\"quoted\" -minus col:val *"), "\"quoted\" \"minus\" \"col\" \"val\"*")
        XCTAssertEqual(FtsQueryBuilder.build("don't"), "\"don\" \"t\"*")
        XCTAssertNil(FtsQueryBuilder.build(""))
        XCTAssertNil(FtsQueryBuilder.build("   "))
        XCTAssertNil(FtsQueryBuilder.build("*\"()-"))

        let many = (1...40).map { "w\($0)" }.joined(separator: " ")
        XCTAssertEqual(FtsQueryBuilder.tokenize(many).count, 16)
    }

    func testFileBackedDatabasePoolOpensPersistsAndReopens() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("songpad-pool-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("songpad.db")

        let pool1 = try SongPadDatabase.open(at: dbURL)
        let repo1 = SongRepositoryImpl(db: pool1, ids: ids, clock: clock)
        let created = try await repo1.create(name: "Persisted Song", adoptTakeId: nil).get()

        let pool2 = try SongPadDatabase.open(at: dbURL)
        let repo2 = SongRepositoryImpl(db: pool2, ids: ids, clock: clock)
        let fetched = await repo2.getSong(songId: created.id)
        XCTAssertEqual(fetched?.name, "Persisted Song")
    }
}
