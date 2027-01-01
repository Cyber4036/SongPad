import Foundation
import GRDB
import SongPadModel

public final class NudgeRepositoryImpl: NudgeRepository, @unchecked Sendable {
    private static let weekMs: Int64 = 7 * 24 * 60 * 60 * 1000

    private let db: SongPadDatabase
    private let ids: any IdGenerator
    private let clock: any Clock

    public init(
        db: SongPadDatabase,
        ids: any IdGenerator = UuidV7.shared,
        clock: any Clock = SystemClock.shared
    ) {
        self.db = db
        self.ids = ids
        self.clock = clock
    }

    public func observeHistory() -> AsyncStream<[Nudge]> {
        db.observeValues { database in
            try NudgeRecord.fetchAll(
                database,
                sql: "SELECT * FROM nudge WHERE deleted = 0 ORDER BY created_at DESC LIMIT 200"
            ).map { $0.toDomain() }
        }
    }

    public func record(candidate: NudgeCandidate, title: String, body: String) async -> Result<Nudge, DomainException> {
        let now = clock.nowMillis()
        let record = NudgeRecord(
            id: ids.newId(),
            targetSongId: candidate.targetSongId,
            targetTakeId: candidate.targetTakeId,
            kind: candidate.kind.rawValue,
            title: title,
            body: body,
            isRead: 0,
            sync: SyncFields.create(now: now)
        )
        return await catchDataError {
            try await db.dbWriter.write { database in
                try record.insert(database)
                return record.toDomain()
            }
        }
    }

    public func markRead(nudgeId: String) async -> Result<Void, DomainException> {
        let now = clock.nowMillis()
        return await catchDataError {
            try await db.dbWriter.write { database in
                guard var nudge = try NudgeRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM nudge WHERE id = ? AND deleted = 0",
                    arguments: [nudgeId]
                ) else {
                    throw DomainException(DataError.notFound(entity: "Nudge", id: nudgeId))
                }
                nudge.isRead = 1
                nudge.sync = nudge.sync.touched(now: now)
                try nudge.update(database)
            }
        }
    }

    public func snapshot() async -> NudgeSnapshot {
        let now = clock.nowMillis()
        let weekAgo = now - Self.weekMs

        return (try? await db.dbWriter.read { database in
            let ongoingSongs = try SongRecord.fetchAll(
                database,
                sql: "SELECT * FROM song WHERE deleted = 0 AND status = ?",
                arguments: [SongStatus.ongoing.rawValue]
            )
            var invested: [NudgeSnapshot.InvestedSong] = []
            invested.reserveCapacity(ongoingSongs.count)
            for song in ongoingSongs {
                let nonEmptySecCount = try Int.fetchOne(
                    database,
                    sql: """
                        SELECT COUNT(*)
                        FROM section sec
                        JOIN lyrics_document d ON d.id = sec.document_id
                        WHERE d.song_id = ? AND d.deleted = 0 AND sec.deleted = 0 AND TRIM(sec.body_text) != ''
                        """,
                    arguments: [song.id]
                ) ?? 0
                let takeCount = try Int.fetchOne(
                    database,
                    sql: "SELECT COUNT(*) FROM take WHERE song_id = ? AND deleted = 0",
                    arguments: [song.id]
                ) ?? 0
                invested.append(
                    NudgeSnapshot.InvestedSong(
                        id: song.id,
                        name: song.name,
                        updatedAt: song.updatedAt,
                        hasLyrics: nonEmptySecCount > 0,
                        hasTakes: takeCount > 0
                    )
                )
            }

            let emptySectionSongs = try SongRecord.fetchAll(
                database,
                sql: """
                    SELECT DISTINCT s.*
                    FROM song s
                    JOIN lyrics_document d ON d.song_id = s.id AND d.deleted = 0
                    JOIN section sec ON sec.document_id = d.id AND sec.deleted = 0
                    WHERE s.deleted = 0 AND s.status = 'ONGOING' AND TRIM(sec.body_text) = ''
                    """
            ).map { NudgeSnapshot.SongRef(id: $0.id, name: $0.name) }

            let unassignedTakes = try TakeRecord.fetchAll(
                database,
                sql: "SELECT * FROM take WHERE song_id IS NULL AND deleted = 0"
            ).map { NudgeSnapshot.TakeRef(id: $0.id, createdAt: $0.createdAt) }

            let recentlyNudged = try String.fetchAll(
                database,
                sql: "SELECT DISTINCT target_song_id FROM nudge WHERE deleted = 0 AND target_song_id IS NOT NULL AND created_at > ?",
                arguments: [weekAgo]
            )
            let lastNudgeAt = try Int64.fetchOne(
                database,
                sql: "SELECT MAX(created_at) FROM nudge WHERE deleted = 0"
            )

            return NudgeSnapshot(
                nowMillis: now,
                ongoingSongsWithEmptySection: emptySectionSongs,
                unassignedTakes: unassignedTakes,
                investedSongs: invested,
                recentlyNudgedSongIds: Set(recentlyNudged),
                lastNudgeAtMillis: lastNudgeAt
            )
        }) ?? NudgeSnapshot(
            nowMillis: now,
            ongoingSongsWithEmptySection: [],
            unassignedTakes: [],
            investedSongs: [],
            recentlyNudgedSongIds: [],
            lastNudgeAtMillis: nil
        )
    }

    public func targetExists(songId: String?, takeId: String?) async -> Bool {
        if let songId {
            return (try? await db.dbWriter.read { database in
                try SongRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM song WHERE id = ? AND deleted = 0",
                    arguments: [songId]
                ) != nil
            }) ?? false
        }
        if let takeId {
            return (try? await db.dbWriter.read { database in
                try TakeRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM take WHERE id = ? AND deleted = 0",
                    arguments: [takeId]
                ) != nil
            }) ?? false
        }
        return false
    }
}
