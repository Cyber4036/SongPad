import Foundation
import GRDB
import SongPadModel

public final class SongRepositoryImpl: SongRepository, @unchecked Sendable {
    private let db: SongPadDatabase
    private let ids: any IdGenerator
    private let clock: any Clock
    private let draftStore: any LyricsDraftStore

    public init(
        db: SongPadDatabase,
        ids: any IdGenerator = UuidV7.shared,
        clock: any Clock = SystemClock.shared,
        draftStore: any LyricsDraftStore = InMemoryLyricsDraftStore()
    ) {
        self.db = db
        self.ids = ids
        self.clock = clock
        self.draftStore = draftStore
    }

    public func observeSongs(filter: SongFilter) -> AsyncStream<[Song]> {
        db.observeValues { database in
            let rows: [SongRecord]
            switch filter {
            case .all:
                rows = try SongRecord.fetchAll(
                    database,
                    sql: "SELECT * FROM song WHERE deleted = 0 AND status != 'ARCHIVED' ORDER BY updated_at DESC"
                )
            case .favorites:
                rows = try SongRecord.fetchAll(
                    database,
                    sql: "SELECT * FROM song WHERE deleted = 0 AND is_favorite = 1 ORDER BY updated_at DESC"
                )
            case .ongoing:
                rows = try SongRecord.fetchAll(
                    database,
                    sql: "SELECT * FROM song WHERE deleted = 0 AND status = ? ORDER BY updated_at DESC",
                    arguments: [SongStatus.ongoing.rawValue]
                )
            case .finished:
                rows = try SongRecord.fetchAll(
                    database,
                    sql: "SELECT * FROM song WHERE deleted = 0 AND status = ? ORDER BY updated_at DESC",
                    arguments: [SongStatus.finished.rawValue]
                )
            case .archived:
                rows = try SongRecord.fetchAll(
                    database,
                    sql: "SELECT * FROM song WHERE deleted = 0 AND status = ? ORDER BY updated_at DESC",
                    arguments: [SongStatus.archived.rawValue]
                )
            }

            let takeCounts = try SongCountRow.fetchAll(
                database,
                sql: "SELECT song_id AS songId, COUNT(*) AS cnt FROM take WHERE deleted = 0 AND song_id IS NOT NULL GROUP BY song_id"
            )
            let sectionCounts = try SongCountRow.fetchAll(
                database,
                sql: """
                    SELECT d.song_id AS songId, COUNT(sec.id) AS cnt
                    FROM lyrics_document d
                    JOIN section sec ON sec.document_id = d.id AND sec.deleted = 0
                    WHERE d.deleted = 0 AND d.song_id IS NOT NULL
                    GROUP BY d.song_id
                    """
            )
            let takeMap = Dictionary(uniqueKeysWithValues: takeCounts.map { ($0.songId, $0.cnt) })
            let secMap = Dictionary(uniqueKeysWithValues: sectionCounts.map { ($0.songId, $0.cnt) })
            return rows.map { row in
                row.toDomain(takeCount: takeMap[row.id] ?? 0, sectionCount: secMap[row.id] ?? 0)
            }
        }
    }

    public func observeSong(songId: String) -> AsyncStream<SongDetail?> {
        let db = self.db
        return combineWithDrafts({
            db.observeValues { database in
                guard let songRow = try SongRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM song WHERE id = ? AND deleted = 0",
                    arguments: [songId]
                ) else {
                    return nil
                }

                let takeRows = try TakeRecord.fetchAll(
                    database,
                    sql: "SELECT * FROM take WHERE song_id = ? AND deleted = 0 ORDER BY created_at DESC",
                    arguments: [songId]
                )
                let takes = try TakeRepositoryImpl.hydrateTakes(takeRows, in: database)

                let lyrics: LyricsDocument?
                if let docRow = try LyricsDocumentRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM lyrics_document WHERE song_id = ? AND deleted = 0",
                    arguments: [songId]
                ) {
                    let secRows = try SectionRecord.fetchAll(
                        database,
                        sql: "SELECT * FROM section WHERE document_id = ? AND deleted = 0 ORDER BY sort_order ASC",
                        arguments: [docRow.id]
                    )
                    lyrics = docRow.toDomain(sections: secRows)
                } else {
                    lyrics = nil
                }

                let noteRows = try NoteRecord.fetchAll(
                    database,
                    sql: "SELECT * FROM note WHERE song_id = ? AND deleted = 0 ORDER BY created_at ASC",
                    arguments: [songId]
                )

                return SongDetail(
                    song: songRow.toDomain(),
                    takes: takes,
                    lyrics: lyrics,
                    notes: noteRows.map { $0.toDomain() }
                )
            }
        }, draftStore: draftStore) { detail, drafts in
            guard let detail else { return nil }
            return SongDetail(
                song: detail.song,
                takes: detail.takes,
                lyrics: detail.lyrics?.withDrafts(drafts),
                notes: detail.notes
            )
        }
    }

    public func create(name: String, adoptTakeId: String?) async -> Result<Song, DomainException> {
        let now = clock.nowMillis()
        let songId = ids.newId()
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return await catchDataError {
            try await db.dbWriter.write { database in
                let record = SongRecord(
                    id: songId,
                    name: trimmed,
                    status: SongStatus.ongoing.rawValue,
                    isFavorite: 0,
                    sync: SyncFields.create(now: now)
                )
                try record.insert(database)
                if let adoptTakeId {
                    guard var take = try TakeRecord.fetchOne(
                        database,
                        sql: "SELECT * FROM take WHERE id = ? AND deleted = 0",
                        arguments: [adoptTakeId]
                    ) else {
                        throw DomainException(DataError.notFound(entity: "Take", id: adoptTakeId))
                    }
                    take.songId = record.id
                    take.sync = take.sync.touched(now: now)
                    try take.update(database)
                }
                return record.toDomain()
            }
        }
    }

    public func setStatus(songId: String, status: SongStatus) async -> Result<Void, DomainException> {
        await mutate(songId: songId) { row in
            row.status = status.rawValue
        }
    }

    public func toggleFavorite(songId: String) async -> Result<Void, DomainException> {
        await mutate(songId: songId) { row in
            row.isFavorite = row.isFavorite == 1 ? 0 : 1
        }
    }

    public func rename(songId: String, name: String) async -> Result<Void, DomainException> {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return domainFailure(DataError.invalidInput(reason: "Give the song a name."))
        }
        if await nameExists(trimmed, excludeId: songId) {
            return domainFailure(DataError.invalidInput(reason: "A song with that name already exists."))
        }
        return await mutate(songId: songId) { row in
            row.name = trimmed
        }
    }

    public func softDelete(songId: String) async -> Result<Void, DomainException> {
        let now = clock.nowMillis()
        return await catchDataError {
            try await db.dbWriter.write { database in
                guard var song = try SongRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM song WHERE id = ? AND deleted = 0",
                    arguments: [songId]
                ) else {
                    throw DomainException(DataError.notFound(entity: "Song", id: songId))
                }
                song.sync = song.sync.softDeleted(now: now)
                try song.update(database)
            }
        }
    }

    public func getSong(songId: String) async -> Song? {
        try? await db.dbWriter.read { database in
            try SongRecord.fetchOne(
                database,
                sql: "SELECT * FROM song WHERE id = ? AND deleted = 0",
                arguments: [songId]
            )?.toDomain()
        }
    }

    public func nameExists(_ name: String, excludeId: String?) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return (try? await db.dbWriter.read { database in
            let count = try Int.fetchOne(
                database,
                sql: "SELECT COUNT(*) FROM song WHERE deleted = 0 AND LOWER(name) = LOWER(?) AND (? IS NULL OR id != ?)",
                arguments: [trimmed, excludeId, excludeId]
            ) ?? 0
            return count > 0
        }) ?? false
    }

    private func mutate(
        songId: String,
        _ transform: @escaping @Sendable (inout SongRecord) -> Void
    ) async -> Result<Void, DomainException> {
        let now = clock.nowMillis()
        return await catchDataError {
            try await db.dbWriter.write { database in
                guard var song = try SongRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM song WHERE id = ? AND deleted = 0",
                    arguments: [songId]
                ) else {
                    throw DomainException(DataError.notFound(entity: "Song", id: songId))
                }
                transform(&song)
                song.sync = song.sync.touched(now: now)
                try song.update(database)
            }
        }
    }
}

func catchDataError<T>(
    defaultDetail: String = "",
    _ block: () async throws -> T
) async -> Result<T, DomainException> {
    do {
        return .success(try await block())
    } catch let error as DomainException {
        return .failure(error)
    } catch let error as any DomainError {
        return .failure(DomainException(error))
    } catch {
        let desc = error.localizedDescription
        return domainFailure(DataError.io(detail: desc.isEmpty ? defaultDetail : desc))
    }
}
