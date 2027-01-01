import Foundation
import GRDB
import SongPadModel

/// GRDB-backed SQLite database for SongPad (schema v2 + FTS5 `search_index` + 12 triggers).
public final class SongPadDatabase: @unchecked Sendable {
    public let dbWriter: any DatabaseWriter

    public static func makeConfiguration() -> Configuration {
        var config = Configuration()
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA foreign_keys = ON")
        }
        return config
    }

    public static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1") { db in
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS `song` (
                    `id` TEXT NOT NULL,
                    `name` TEXT NOT NULL,
                    `status` TEXT NOT NULL,
                    `is_favorite` INTEGER NOT NULL DEFAULT 0,
                    `created_at` INTEGER NOT NULL,
                    `updated_at` INTEGER NOT NULL,
                    `deleted` INTEGER NOT NULL DEFAULT 0,
                    `deleted_at` INTEGER,
                    `sync_state` TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
                    `revision` INTEGER NOT NULL DEFAULT 1,
                    PRIMARY KEY(`id`)
                )
                """)
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_song_updated_at` ON `song` (`updated_at`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_song_sync_state` ON `song` (`sync_state`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_song_status` ON `song` (`status`)")

            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS `take` (
                    `id` TEXT NOT NULL,
                    `song_id` TEXT,
                    `name` TEXT NOT NULL,
                    `type` TEXT NOT NULL,
                    `status` TEXT NOT NULL,
                    `duration_ms` INTEGER NOT NULL,
                    `audio_asset_id` TEXT,
                    `midi_asset_id` TEXT,
                    `created_at` INTEGER NOT NULL,
                    `updated_at` INTEGER NOT NULL,
                    `deleted` INTEGER NOT NULL DEFAULT 0,
                    `deleted_at` INTEGER,
                    `sync_state` TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
                    `revision` INTEGER NOT NULL DEFAULT 1,
                    PRIMARY KEY(`id`),
                    FOREIGN KEY(`song_id`) REFERENCES `song`(`id`) ON UPDATE NO ACTION ON DELETE CASCADE
                )
                """)
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_take_song_id` ON `take` (`song_id`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_take_status` ON `take` (`status`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_take_updated_at` ON `take` (`updated_at`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_take_sync_state` ON `take` (`sync_state`)")

            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS `audio_asset` (
                    `id` TEXT NOT NULL,
                    `take_id` TEXT NOT NULL,
                    `relative_path` TEXT NOT NULL,
                    `mime_type` TEXT NOT NULL,
                    `sample_rate` INTEGER NOT NULL,
                    `bit_depth` INTEGER NOT NULL,
                    `byte_size` INTEGER NOT NULL,
                    `peaks_path` TEXT,
                    `created_at` INTEGER NOT NULL,
                    `updated_at` INTEGER NOT NULL,
                    `deleted` INTEGER NOT NULL DEFAULT 0,
                    `deleted_at` INTEGER,
                    `sync_state` TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
                    `revision` INTEGER NOT NULL DEFAULT 1,
                    PRIMARY KEY(`id`),
                    FOREIGN KEY(`take_id`) REFERENCES `take`(`id`) ON UPDATE NO ACTION ON DELETE CASCADE
                )
                """)
            try db.execute(sql: "CREATE UNIQUE INDEX IF NOT EXISTS `index_audio_asset_take_id` ON `audio_asset` (`take_id`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_audio_asset_updated_at` ON `audio_asset` (`updated_at`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_audio_asset_sync_state` ON `audio_asset` (`sync_state`)")

            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS `midi_asset` (
                    `id` TEXT NOT NULL,
                    `take_id` TEXT NOT NULL,
                    `relative_path` TEXT NOT NULL,
                    `ppq` INTEGER NOT NULL,
                    `byte_size` INTEGER NOT NULL,
                    `event_count` INTEGER NOT NULL DEFAULT 0,
                    `created_at` INTEGER NOT NULL,
                    `updated_at` INTEGER NOT NULL,
                    `deleted` INTEGER NOT NULL DEFAULT 0,
                    `deleted_at` INTEGER,
                    `sync_state` TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
                    `revision` INTEGER NOT NULL DEFAULT 1,
                    PRIMARY KEY(`id`),
                    FOREIGN KEY(`take_id`) REFERENCES `take`(`id`) ON UPDATE NO ACTION ON DELETE CASCADE
                )
                """)
            try db.execute(sql: "CREATE UNIQUE INDEX IF NOT EXISTS `index_midi_asset_take_id` ON `midi_asset` (`take_id`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_midi_asset_updated_at` ON `midi_asset` (`updated_at`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_midi_asset_sync_state` ON `midi_asset` (`sync_state`)")

            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS `lyrics_document` (
                    `id` TEXT NOT NULL,
                    `song_id` TEXT NOT NULL,
                    `created_at` INTEGER NOT NULL,
                    `updated_at` INTEGER NOT NULL,
                    `deleted` INTEGER NOT NULL DEFAULT 0,
                    `deleted_at` INTEGER,
                    `sync_state` TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
                    `revision` INTEGER NOT NULL DEFAULT 1,
                    PRIMARY KEY(`id`),
                    FOREIGN KEY(`song_id`) REFERENCES `song`(`id`) ON UPDATE NO ACTION ON DELETE CASCADE
                )
                """)
            try db.execute(sql: "CREATE UNIQUE INDEX IF NOT EXISTS `index_lyrics_document_song_id` ON `lyrics_document` (`song_id`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_lyrics_document_updated_at` ON `lyrics_document` (`updated_at`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_lyrics_document_sync_state` ON `lyrics_document` (`sync_state`)")

            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS `section` (
                    `id` TEXT NOT NULL,
                    `document_id` TEXT NOT NULL,
                    `tag` TEXT NOT NULL,
                    `custom_label` TEXT,
                    `number` INTEGER,
                    `body_text` TEXT NOT NULL,
                    `sort_order` INTEGER NOT NULL,
                    `created_at` INTEGER NOT NULL,
                    `updated_at` INTEGER NOT NULL,
                    `deleted` INTEGER NOT NULL DEFAULT 0,
                    `deleted_at` INTEGER,
                    `sync_state` TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
                    `revision` INTEGER NOT NULL DEFAULT 1,
                    PRIMARY KEY(`id`),
                    FOREIGN KEY(`document_id`) REFERENCES `lyrics_document`(`id`) ON UPDATE NO ACTION ON DELETE CASCADE
                )
                """)
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_section_document_id_sort_order` ON `section` (`document_id`, `sort_order`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_section_updated_at` ON `section` (`updated_at`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_section_sync_state` ON `section` (`sync_state`)")

            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS `note` (
                    `id` TEXT NOT NULL,
                    `song_id` TEXT NOT NULL,
                    `body_text` TEXT NOT NULL,
                    `voice_take_id` TEXT,
                    `media_uri` TEXT,
                    `section_ref_id` TEXT,
                    `take_ref_id` TEXT,
                    `created_at` INTEGER NOT NULL,
                    `updated_at` INTEGER NOT NULL,
                    `deleted` INTEGER NOT NULL DEFAULT 0,
                    `deleted_at` INTEGER,
                    `sync_state` TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
                    `revision` INTEGER NOT NULL DEFAULT 1,
                    PRIMARY KEY(`id`),
                    FOREIGN KEY(`song_id`) REFERENCES `song`(`id`) ON UPDATE NO ACTION ON DELETE CASCADE,
                    FOREIGN KEY(`voice_take_id`) REFERENCES `take`(`id`) ON UPDATE NO ACTION ON DELETE SET NULL
                )
                """)
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_note_song_id` ON `note` (`song_id`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_note_voice_take_id` ON `note` (`voice_take_id`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_note_updated_at` ON `note` (`updated_at`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_note_sync_state` ON `note` (`sync_state`)")

            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS `nudge` (
                    `id` TEXT NOT NULL,
                    `target_song_id` TEXT,
                    `target_take_id` TEXT,
                    `kind` TEXT NOT NULL,
                    `title` TEXT NOT NULL,
                    `body` TEXT NOT NULL,
                    `is_read` INTEGER NOT NULL DEFAULT 0,
                    `created_at` INTEGER NOT NULL,
                    `updated_at` INTEGER NOT NULL,
                    `deleted` INTEGER NOT NULL DEFAULT 0,
                    `deleted_at` INTEGER,
                    `sync_state` TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
                    `revision` INTEGER NOT NULL DEFAULT 1,
                    PRIMARY KEY(`id`),
                    FOREIGN KEY(`target_song_id`) REFERENCES `song`(`id`) ON UPDATE NO ACTION ON DELETE SET NULL
                )
                """)
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_nudge_target_song_id` ON `nudge` (`target_song_id`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_nudge_updated_at` ON `nudge` (`updated_at`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_nudge_sync_state` ON `nudge` (`sync_state`)")

            for statement in SearchIndexDdl.allStatements {
                try db.execute(sql: statement)
            }
        }

        // Migration1To2: makes lyrics_document.song_id nullable and adds name TEXT NOT NULL DEFAULT ''
        migrator.registerMigration("v2", foreignKeyChecks: .deferred) { db in
            // Drop triggers referencing `lyrics_document` before dropping/renaming the table so
            // SQLite 3.25+ ALTER TABLE RENAME trigger validation succeeds; SearchIndexDdl.allStatements recreates them below.
            try db.execute(sql: "DROP TRIGGER IF EXISTS `section_ai`")
            try db.execute(sql: "DROP TRIGGER IF EXISTS `section_au`")
            try db.execute(sql: "DROP TRIGGER IF EXISTS `section_ad`")
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS `lyrics_document_new` (
                    `id` TEXT NOT NULL,
                    `song_id` TEXT,
                    `name` TEXT NOT NULL DEFAULT '',
                    `created_at` INTEGER NOT NULL,
                    `updated_at` INTEGER NOT NULL,
                    `deleted` INTEGER NOT NULL DEFAULT 0,
                    `deleted_at` INTEGER,
                    `sync_state` TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
                    `revision` INTEGER NOT NULL DEFAULT 1,
                    PRIMARY KEY(`id`),
                    FOREIGN KEY(`song_id`) REFERENCES `song`(`id`) ON UPDATE NO ACTION ON DELETE CASCADE
                )
                """)
            try db.execute(sql: """
                INSERT INTO `lyrics_document_new` (`id`, `song_id`, `name`, `created_at`, `updated_at`, `deleted`, `deleted_at`, `sync_state`, `revision`)
                SELECT `id`, `song_id`, '', `created_at`, `updated_at`, `deleted`, `deleted_at`, `sync_state`, `revision` FROM `lyrics_document`
                """)
            try db.execute(sql: "DROP TABLE `lyrics_document`")
            try db.execute(sql: "ALTER TABLE `lyrics_document_new` RENAME TO `lyrics_document`")
            try db.execute(sql: "CREATE UNIQUE INDEX IF NOT EXISTS `index_lyrics_document_song_id` ON `lyrics_document` (`song_id`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_lyrics_document_updated_at` ON `lyrics_document` (`updated_at`)")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_lyrics_document_sync_state` ON `lyrics_document` (`sync_state`)")

            for statement in SearchIndexDdl.allStatements {
                try db.execute(sql: statement)
            }
            for statement in SearchIndexDdl.rebuild {
                try db.execute(sql: statement)
            }
        }

        return migrator
    }

    public init(dbWriter: any DatabaseWriter, migrate: Bool = true) throws {
        self.dbWriter = dbWriter
        if migrate {
            try Self.migrator.migrate(dbWriter)
        }
    }

    public static func inMemory() throws -> SongPadDatabase {
        let queue = try DatabaseQueue(configuration: makeConfiguration())
        return try SongPadDatabase(dbWriter: queue, migrate: true)
    }

    public static func open(at url: URL) throws -> SongPadDatabase {
        let parent = url.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: parent.path) {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        let pool = try DatabasePool(path: url.path, configuration: makeConfiguration())
        return try SongPadDatabase(dbWriter: pool, migrate: true)
    }

    public static func open(path: String) throws -> SongPadDatabase {
        try open(at: URL(fileURLWithPath: path))
    }

    func observeValues<T: Sendable>(
        _ fetch: @escaping @Sendable (Database) throws -> T
    ) -> AsyncStream<T> {
        dbWriter.observeStream(fetch)
    }

    // MARK: - Internal helpers for tests without exposing GRDB types

    static func inMemoryAtV1() throws -> SongPadDatabase {
        let queue = try DatabaseQueue(configuration: makeConfiguration())
        try migrator.migrate(queue, upTo: "v1")
        return try SongPadDatabase(dbWriter: queue, migrate: false)
    }

    func migrateToLatest() throws {
        try Self.migrator.migrate(dbWriter)
    }

    func executeRawSQL(_ sql: String) throws {
        try dbWriter.write { db in
            try db.execute(sql: sql)
        }
    }

    func queryInt(_ sql: String) throws -> Int {
        try dbWriter.read { db in
            try Int.fetchOne(db, sql: sql) ?? 0
        }
    }

    func queryString(_ sql: String) throws -> String? {
        try dbWriter.read { db in
            try String.fetchOne(db, sql: sql)
        }
    }

    func rawForeignKeysEnabled() throws -> Bool {
        try queryInt("PRAGMA foreign_keys") == 1
    }

    func rawTableNames() throws -> [String] {
        try dbWriter.read { db in
            try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name")
        }
    }

    func rawTriggerNames() throws -> [String] {
        try dbWriter.read { db in
            try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'trigger' ORDER BY name")
        }
    }

    func rawIndexNames(table: String) throws -> [String] {
        try dbWriter.read { db in
            try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name = ? ORDER BY name", arguments: [table])
        }
    }

    func rawColumnNames(table: String) throws -> [String] {
        try dbWriter.read { db in
            try Row.fetchAll(db, sql: "PRAGMA table_info(\(table))").compactMap { $0["name"] as String? }
        }
    }

    func rawSearchRows(query: String, songId: String? = nil) throws -> [SearchRow] {
        guard let match = FtsQueryBuilder.build(query) else { return [] }
        return try dbWriter.read { db in
            try SearchRow.fetchAll(db, sql: SearchIndexDdl.searchSql, arguments: [match, songId, songId])
        }
    }

    func rawHardDeleteSong(id: String) throws {
        try dbWriter.write { db in
            try db.execute(sql: "DELETE FROM song WHERE id = ?", arguments: [id])
        }
    }

    func rawHardDeleteTake(id: String) throws {
        try dbWriter.write { db in
            try db.execute(sql: "DELETE FROM take WHERE id = ?", arguments: [id])
        }
    }

    func rawSongExistsIncludingDeleted(id: String) throws -> Bool {
        try dbWriter.read { db in
            try SongRecord.exists(db, key: id)
        }
    }

    func rawTakeExistsIncludingDeleted(id: String) throws -> Bool {
        try dbWriter.read { db in
            try TakeRecord.exists(db, key: id)
        }
    }

    func rawNoteExistsIncludingDeleted(id: String) throws -> Bool {
        try dbWriter.read { db in
            try NoteRecord.exists(db, key: id)
        }
    }

    func rawInsertRecordingPlaceholderTake(id: String, songId: String?, name: String, createdAt: Int64) throws {
        try dbWriter.write { db in
            let sync = SyncFields.create(now: createdAt)
            let record = TakeRecord(
                id: id,
                songId: songId,
                name: name,
                type: TakeType.voice.rawValue,
                status: TakeStatus.recording.rawValue,
                durationMs: 0,
                audioAssetId: nil,
                midiAssetId: nil,
                sync: sync
            )
            try record.insert(db)
        }
    }
}

private extension DatabaseReader {
    func observeStream<T: Sendable>(
        _ fetch: @escaping @Sendable (Database) throws -> T
    ) -> AsyncStream<T> {
        AsyncStream { continuation in
            let task = Task {
                let observation = ValueObservation.tracking(fetch)
                do {
                    for try await value in observation.values(in: self) {
                        if Task.isCancelled { break }
                        continuation.yield(value)
                    }
                } catch {
                    // Observation terminated or database closed.
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}

/// Combines a GRDB observation stream factory with `LyricsDraftStore.draftsStream`.
func combineWithDrafts<A: Sendable, Output: Sendable>(
    _ makeDbStream: @escaping @Sendable () -> AsyncStream<A>,
    draftStore: any LyricsDraftStore,
    transform: @escaping @Sendable (A, [String: SectionDraft]) -> Output
) -> AsyncStream<Output> {
    AsyncStream { continuation in
        let lock = NSLock()
        let state = DraftCombineBox<A>(drafts: draftStore.currentDrafts)

        let dbTask = Task {
            for await a in makeDbStream() {
                if Task.isCancelled { break }
                lock.lock()
                state.latestA = a
                let output = transform(a, state.latestDrafts)
                lock.unlock()
                continuation.yield(output)
            }
            continuation.finish()
        }

        let draftTask = Task {
            var isFirst = true
            for await drafts in draftStore.draftsStream {
                if Task.isCancelled { break }
                if isFirst {
                    isFirst = false
                    lock.lock()
                    let changed: Output?
                    if state.latestDrafts == drafts {
                        changed = nil
                    } else {
                        state.latestDrafts = drafts
                        changed = state.latestA.map { transform($0, drafts) }
                    }
                    lock.unlock()
                    if let changed {
                        continuation.yield(changed)
                    }
                    continue
                }
                lock.lock()
                state.latestDrafts = drafts
                let output = state.latestA.map { transform($0, drafts) }
                lock.unlock()
                if let output {
                    continuation.yield(output)
                }
            }
        }

        continuation.onTermination = { _ in
            dbTask.cancel()
            draftTask.cancel()
        }
    }
}

private final class DraftCombineBox<A>: @unchecked Sendable {
    var latestA: A?
    var latestDrafts: [String: SectionDraft]

    init(drafts: [String: SectionDraft]) {
        self.latestDrafts = drafts
    }
}
