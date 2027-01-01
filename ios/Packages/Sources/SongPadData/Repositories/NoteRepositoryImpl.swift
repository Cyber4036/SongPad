import Foundation
import GRDB
import SongPadModel

public final class NoteRepositoryImpl: NoteRepository, @unchecked Sendable {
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

    public func observeForSong(songId: String) -> AsyncStream<[Note]> {
        db.observeValues { database in
            try NoteRecord.fetchAll(
                database,
                sql: "SELECT * FROM note WHERE song_id = ? AND deleted = 0 ORDER BY created_at ASC",
                arguments: [songId]
            ).map { $0.toDomain() }
        }
    }

    public func create(draft: NoteDraft) async -> Result<Note, DomainException> {
        if let validationError = NoteValidation.validate(draft) {
            return domainFailure(validationError)
        }
        let now = clock.nowMillis()
        let noteId = draft.id ?? ids.newId()
        let record = NoteRecord(
            id: noteId,
            songId: draft.songId,
            bodyText: draft.bodyText.trimmingCharacters(in: .whitespacesAndNewlines),
            voiceTakeId: draft.voiceTakeId,
            mediaUri: draft.mediaUri,
            sectionRefId: draft.sectionRefId,
            takeRefId: draft.takeRefId,
            sync: SyncFields.create(now: now)
        )
        return await catchDataError {
            try await db.dbWriter.write { database in
                try record.insert(database)
                return record.toDomain()
            }
        }
    }

    public func update(noteId: String, bodyText: String) async -> Result<Void, DomainException> {
        let now = clock.nowMillis()
        let trimmed = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        return await catchDataError {
            try await db.dbWriter.write { database in
                guard var note = try NoteRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM note WHERE id = ? AND deleted = 0",
                    arguments: [noteId]
                ) else {
                    throw DomainException(DataError.notFound(entity: "Note", id: noteId))
                }
                guard NoteValidation.hasContent(
                    bodyText: trimmed,
                    voiceTakeId: note.voiceTakeId,
                    mediaUri: note.mediaUri
                ) else {
                    throw DomainException(DataError.invalidInput(reason: "A note needs text, a voice note, or an attachment."))
                }
                note.bodyText = trimmed
                note.sync = note.sync.touched(now: now)
                try note.update(database)
            }
        }
    }

    public func softDelete(noteId: String) async -> Result<Void, DomainException> {
        let now = clock.nowMillis()
        return await catchDataError {
            try await db.dbWriter.write { database in
                guard var note = try NoteRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM note WHERE id = ? AND deleted = 0",
                    arguments: [noteId]
                ) else {
                    throw DomainException(DataError.notFound(entity: "Note", id: noteId))
                }
                note.sync = note.sync.softDeleted(now: now)
                try note.update(database)
            }
        }
    }
}
