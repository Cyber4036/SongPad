import Foundation
import GRDB
import SongPadModel

public struct PurgeResult: Sendable, Equatable {
    public let purgedTakeIds: [String]
    public let purgedNoteIds: [String]
    public let purgedSongIds: [String]

    public init(purgedTakeIds: [String], purgedNoteIds: [String], purgedSongIds: [String]) {
        self.purgedTakeIds = purgedTakeIds
        self.purgedNoteIds = purgedNoteIds
        self.purgedSongIds = purgedSongIds
    }
}

/// Hard-deletes soft-deleted `take`, `note`, and `song` rows (and their take/note files) older than 7 days.
public final class PurgeTask: @unchecked Sendable {
    public static let retentionMs: Int64 = 7 * 24 * 60 * 60 * 1000

    private let db: SongPadDatabase
    private let files: any TakeFileStore
    private let clock: any Clock

    public init(
        db: SongPadDatabase,
        files: any TakeFileStore,
        clock: any Clock = SystemClock.shared
    ) {
        self.db = db
        self.files = files
        self.clock = clock
    }

    @discardableResult
    public func run() async throws -> PurgeResult {
        let cutoff = clock.nowMillis() - Self.retentionMs

        let takeIds = try await db.dbWriter.read { database in
            try String.fetchAll(
                database,
                sql: "SELECT id FROM take WHERE deleted = 1 AND deleted_at < ?",
                arguments: [cutoff]
            )
        }
        for id in takeIds {
            _ = files.deleteTakeFiles(takeId: id)
            try await db.dbWriter.write { database in
                try database.execute(sql: "DELETE FROM take WHERE id = ?", arguments: [id])
            }
        }

        let noteIds = try await db.dbWriter.read { database in
            try String.fetchAll(
                database,
                sql: "SELECT id FROM note WHERE deleted = 1 AND deleted_at < ?",
                arguments: [cutoff]
            )
        }
        for id in noteIds {
            _ = files.deleteNoteFiles(noteId: id)
            try await db.dbWriter.write { database in
                try database.execute(sql: "DELETE FROM note WHERE id = ?", arguments: [id])
            }
        }

        let songIds = try await db.dbWriter.read { database in
            try String.fetchAll(
                database,
                sql: "SELECT id FROM song WHERE deleted = 1 AND deleted_at < ?",
                arguments: [cutoff]
            )
        }
        for id in songIds {
            // Children cascade in the DB; orphan files are reconciled by OrphanCleanupTask after the 24 h grace.
            try await db.dbWriter.write { database in
                try database.execute(sql: "DELETE FROM song WHERE id = ?", arguments: [id])
            }
        }

        return PurgeResult(
            purgedTakeIds: takeIds,
            purgedNoteIds: noteIds,
            purgedSongIds: songIds
        )
    }
}

public enum OrphanCleanupOutcome: Sendable, Equatable {
    case deferred
    case completed(deletedTakeIds: [String], deletedNoteIds: [String])
}

/// Normative 4-rule orphan cleanup:
/// 1. Directory name has no referencing row in `take`, `audio_asset`, or `midi_asset` (including soft-deleted rows).
/// 2. Newest `mtime` of directory and its files is older than 24 hours.
/// 3. Directory contains neither `audio.pcm.tmp` nor `events.log`.
/// 4. `CaptureSessionFlag.isActive` is `false` (checked before scan and re-checked immediately before deletion).
public final class OrphanCleanupTask: @unchecked Sendable {
    public static let graceMs: Int64 = 24 * 60 * 60 * 1000
    private static let logTag = "OrphanCleanup"

    private let db: SongPadDatabase
    private let files: any TakeFileStore
    private let clock: any Clock
    private let logger: any Logger

    public init(
        db: SongPadDatabase,
        files: any TakeFileStore,
        clock: any Clock = SystemClock.shared,
        logger: any Logger = NoopLogger.shared
    ) {
        self.db = db
        self.files = files
        self.clock = clock
        self.logger = logger
    }

    @discardableResult
    public func run() async throws -> OrphanCleanupOutcome {
        // Rule 4 (pre-scan): defer entire run if a capture session is active.
        if CaptureSessionFlag.isActive {
            logger.d(Self.logTag, "capture active — deferring orphan cleanup entirely (rule 4)")
            return .deferred
        }

        let now = clock.nowMillis()
        let referencedTakeIds = try await db.dbWriter.read { database -> Set<String> in
            let takeIds = try String.fetchAll(database, sql: "SELECT id FROM take")
            let audioTakeIds = try String.fetchAll(database, sql: "SELECT DISTINCT take_id FROM audio_asset")
            let midiTakeIds = try String.fetchAll(database, sql: "SELECT DISTINCT take_id FROM midi_asset")
            return Set(takeIds + audioTakeIds + midiTakeIds)
        }

        let takeCandidates = files.listTakeDirs().filter { dir in
            isCollectableTakeDir(dir, referenced: referencedTakeIds, nowMillis: now)
        }
        for dir in takeCandidates {
            logger.d(Self.logTag, "would delete orphan take dir \(dir.lastPathComponent)")
        }

        let referencedNoteIds = try await db.dbWriter.read { database -> Set<String> in
            Set(try String.fetchAll(database, sql: "SELECT id FROM note"))
        }
        let noteCandidates = listNoteDirs().filter { dir in
            !referencedNoteIds.contains(dir.lastPathComponent) && newestMtimeMillis(dir) < (now - Self.graceMs)
        }
        for dir in noteCandidates {
            logger.d(Self.logTag, "would delete orphan note dir \(dir.lastPathComponent)")
        }

        // Rule 4 (belt-and-braces re-check immediately before deletion).
        if CaptureSessionFlag.isActive {
            logger.d(Self.logTag, "capture became active — deferring orphan cleanup before deletion (rule 4)")
            return .deferred
        }

        let fm = FileManager.default
        var deletedTakeIds: [String] = []
        for dir in takeCandidates {
            do {
                try fm.removeItem(at: dir)
                deletedTakeIds.append(dir.lastPathComponent)
            } catch {
                logger.w(Self.logTag, "failed deleting orphan take dir \(dir.lastPathComponent)", error: error)
            }
        }

        var deletedNoteIds: [String] = []
        for dir in noteCandidates {
            do {
                try fm.removeItem(at: dir)
                deletedNoteIds.append(dir.lastPathComponent)
            } catch {
                logger.w(Self.logTag, "failed deleting orphan note dir \(dir.lastPathComponent)", error: error)
            }
        }

        return .completed(deletedTakeIds: deletedTakeIds, deletedNoteIds: deletedNoteIds)
    }

    private func isCollectableTakeDir(_ dir: URL, referenced: Set<String>, nowMillis: Int64) -> Bool {
        let takeId = dir.lastPathComponent
        if referenced.contains(takeId) { return false }                         // Rule 1
        if newestMtimeMillis(dir) >= (nowMillis - Self.graceMs) { return false } // Rule 2
        let fm = FileManager.default
        let tmpPath = dir.appendingPathComponent(TakePaths.audioPcmTmp, isDirectory: false).path
        let eventsPath = dir.appendingPathComponent(TakePaths.eventsLog, isDirectory: false).path
        if fm.fileExists(atPath: tmpPath) || fm.fileExists(atPath: eventsPath) {
            return false                                                         // Rule 3
        }
        return true
    }

    private func listNoteDirs() -> [URL] {
        let fm = FileManager.default
        let root = files.notesRoot()
        guard let urls = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
    }

    private func newestMtimeMillis(_ dir: URL) -> Int64 {
        let fm = FileManager.default
        var newest = modificationMillis(at: dir)
        if let contents = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) {
            for item in contents {
                let mtime = modificationMillis(at: item)
                if mtime > newest {
                    newest = mtime
                }
            }
        }
        return newest
    }

    private func modificationMillis(at url: URL) -> Int64 {
        if let values = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
           let date = values.contentModificationDate {
            return Int64(date.timeIntervalSince1970 * 1000.0)
        }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let date = attrs[.modificationDate] as? Date {
            return Int64(date.timeIntervalSince1970 * 1000.0)
        }
        return 0
    }
}
