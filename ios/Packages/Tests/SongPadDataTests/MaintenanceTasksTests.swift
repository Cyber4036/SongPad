import XCTest
@testable import SongPadData
import SongPadModel
import SongPadDataTesting

final class MaintenanceTasksTests: XCTestCase {
    private var db: SongPadDatabase!
    private var clock: FakeClock!
    private var ids: SequentialIdGenerator!
    private var tempRoot: URL!
    private var fileStore: FileTakeFileStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        CaptureSessionFlag.set(false)
        db = try SongPadDatabase.inMemory()
        clock = FakeClock(now: 1_700_000_000_000)
        ids = SequentialIdGenerator(prefix: "maint")
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("songpad-maint-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        fileStore = FileTakeFileStore(rootURL: tempRoot)
    }

    override func tearDownWithError() throws {
        CaptureSessionFlag.set(false)
        db = nil
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try super.tearDownWithError()
    }

    func testPurgeTaskDeletesOnlyEntitiesPastSevenDayRetentionWindowAndTheirFiles() async throws {
        let songs = SongRepositoryImpl(db: db, ids: ids, clock: clock)
        let takes = TakeRepositoryImpl(db: db, files: fileStore, ids: ids, clock: clock)
        let notes = NoteRepositoryImpl(db: db, ids: ids, clock: clock)

        let song = try await songs.create(name: "Active Song", adoptTakeId: nil).get()

        let oldTakeId = ids.newId()
        _ = fileStore.takeDir(takeId: oldTakeId)
        try Data([1, 2]).write(to: fileStore.fileURL(for: TakePaths.pcm(oldTakeId)))
        let oldTake = try await takes.commit(
            draft: TakeDraft(
                takeId: oldTakeId,
                name: "Old Deleted Take",
                type: .voice,
                songId: song.id,
                newSongName: nil,
                audio: CapturedAudio(takeId: oldTakeId, relativePath: TakePaths.pcm(oldTakeId), frames: 48_000, byteSize: 96_000, peaksPath: nil),
                midi: nil,
                qualityMode: .standard
            )
        ).get()
        try await takes.softDelete(takeId: oldTake.id).get()

        let oldNote = try await notes.create(draft: NoteDraft(songId: song.id, bodyText: "Old note")).get()
        _ = fileStore.noteDir(noteId: oldNote.id)
        try Data([9]).write(to: fileStore.fileURL(for: TakePaths.noteImage(oldNote.id)))
        try await notes.softDelete(noteId: oldNote.id).get()

        // Advance 6 days -> recent soft delete must NOT be purged.
        clock.advance(by: 6 * 24 * 60 * 60 * 1000)
        let recentTakeId = ids.newId()
        _ = fileStore.takeDir(takeId: recentTakeId)
        try Data([3, 4]).write(to: fileStore.fileURL(for: TakePaths.pcm(recentTakeId)))
        let recentTake = try await takes.commit(
            draft: TakeDraft(
                takeId: recentTakeId,
                name: "Recent Deleted Take",
                type: .voice,
                songId: song.id,
                newSongName: nil,
                audio: CapturedAudio(takeId: recentTakeId, relativePath: TakePaths.pcm(recentTakeId), frames: 48_000, byteSize: 96_000, peaksPath: nil),
                midi: nil,
                qualityMode: .standard
            )
        ).get()
        try await takes.softDelete(takeId: recentTake.id).get()

        // Advance 2 more days -> oldTake & oldNote are 8 days old; recentTake is 2 days old.
        clock.advance(by: 2 * 24 * 60 * 60 * 1000)

        let purge = PurgeTask(db: db, files: fileStore, clock: clock)
        let result = try await purge.run()

        XCTAssertEqual(result.purgedTakeIds, [oldTake.id])
        XCTAssertEqual(result.purgedNoteIds, [oldNote.id])
        XCTAssertFalse(try db.rawTakeExistsIncludingDeleted(id: oldTake.id))
        XCTAssertFalse(fileStore.exists(TakePaths.pcm(oldTake.id)))
        XCTAssertFalse(try db.rawNoteExistsIncludingDeleted(id: oldNote.id))
        XCTAssertFalse(fileStore.exists(TakePaths.noteImage(oldNote.id)))

        XCTAssertTrue(try db.rawTakeExistsIncludingDeleted(id: recentTake.id))
        XCTAssertTrue(fileStore.exists(TakePaths.pcm(recentTake.id)))
    }

    func testOrphanCleanupEnforcesAllFourSafetyRules() async throws {
        let takes = TakeRepositoryImpl(db: db, files: fileStore, ids: ids, clock: clock)
        let staleDate = Date(timeIntervalSince1970: Double(clock.nowMillis() - 48 * 60 * 60 * 1000) / 1000.0)
        let recentDate = Date(timeIntervalSince1970: Double(clock.nowMillis() - 2 * 60 * 60 * 1000) / 1000.0)

        // Rule 1: Soft-deleted take still has DB row -> NOT an orphan, even if mtime > 24h.
        let softDeletedId = ids.newId()
        let softDir = fileStore.takeDir(takeId: softDeletedId)
        try Data([1]).write(to: fileStore.fileURL(for: TakePaths.pcm(softDeletedId)))
        _ = try await takes.commit(
            draft: TakeDraft(
                takeId: softDeletedId,
                name: "Soft Deleted",
                type: .voice,
                songId: nil,
                newSongName: nil,
                audio: CapturedAudio(takeId: softDeletedId, relativePath: TakePaths.pcm(softDeletedId), frames: 48_000, byteSize: 96_000, peaksPath: nil),
                midi: nil,
                qualityMode: .standard
            )
        ).get()
        try await takes.softDelete(takeId: softDeletedId).get()
        try setMtime(staleDate, onDirectory: softDir)

        // Rule 2: Unreferenced dir newer than 24h -> kept.
        let freshOrphanId = "orphan-fresh"
        let freshDir = fileStore.takeDir(takeId: freshOrphanId)
        try Data([1]).write(to: fileStore.fileURL(for: TakePaths.pcm(freshOrphanId)))
        try setMtime(recentDate, onDirectory: freshDir)

        // Rule 3a: Unreferenced stale dir containing audio.pcm.tmp -> kept.
        let tmpOrphanId = "orphan-pcm-tmp"
        let tmpDir = fileStore.takeDir(takeId: tmpOrphanId)
        try Data([1]).write(to: fileStore.fileURL(for: TakePaths.pcmTmp(tmpOrphanId)))
        try setMtime(staleDate, onDirectory: tmpDir)

        // Rule 3b: Unreferenced stale dir containing events.log -> kept.
        let eventsOrphanId = "orphan-events"
        let eventsDir = fileStore.takeDir(takeId: eventsOrphanId)
        try Data([1]).write(to: fileStore.fileURL(for: TakePaths.eventsLog(eventsOrphanId)))
        try setMtime(staleDate, onDirectory: eventsDir)

        // Eligible orphan take dir (all 4 rules pass) + eligible orphan note dir.
        let collectableId = "orphan-collectable"
        let collectableDir = fileStore.takeDir(takeId: collectableId)
        try Data([1]).write(to: fileStore.fileURL(for: TakePaths.pcm(collectableId)))
        try setMtime(staleDate, onDirectory: collectableDir)

        let collectableNoteId = "orphan-note"
        let noteDir = fileStore.noteDir(noteId: collectableNoteId)
        try Data([1]).write(to: fileStore.fileURL(for: TakePaths.noteImage(collectableNoteId)))
        try setMtime(staleDate, onDirectory: noteDir)

        let cleanup = OrphanCleanupTask(db: db, files: fileStore, clock: clock)

        // Rule 4: When CaptureSessionFlag.isActive == true, defer entire run and delete nothing.
        CaptureSessionFlag.set(true)
        let deferredOutcome = try await cleanup.run()
        XCTAssertEqual(deferredOutcome, .deferred)
        XCTAssertTrue(FileManager.default.fileExists(atPath: collectableDir.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: noteDir.path))

        // Clear capture flag -> only eligible orphan dirs are deleted.
        CaptureSessionFlag.set(false)
        let completedOutcome = try await cleanup.run()
        XCTAssertEqual(
            completedOutcome,
            .completed(deletedTakeIds: [collectableId], deletedNoteIds: [collectableNoteId])
        )

        XCTAssertTrue(FileManager.default.fileExists(atPath: softDir.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: freshDir.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: tmpDir.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: eventsDir.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: collectableDir.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: noteDir.path))
    }

    private func setMtime(_ date: Date, onDirectory dir: URL) throws {
        let fm = FileManager.default
        if let children = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for child in children {
                try fm.setAttributes([.modificationDate: date], ofItemAtPath: child.path)
            }
        }
        try fm.setAttributes([.modificationDate: date], ofItemAtPath: dir.path)
    }
}
