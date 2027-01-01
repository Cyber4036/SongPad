import Foundation
import GRDB
import SongPadModel

public final class LyricsRepositoryImpl: LyricsRepository, @unchecked Sendable {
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

    public func observeDocument(songId: String) -> AsyncStream<LyricsDocument?> {
        let db = self.db
        return combineWithDrafts({
            db.observeValues { database in
                guard let doc = try LyricsDocumentRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM lyrics_document WHERE song_id = ? AND deleted = 0",
                    arguments: [songId]
                ) else {
                    return nil
                }
                let sections = try SectionRecord.fetchAll(
                    database,
                    sql: "SELECT * FROM section WHERE document_id = ? AND deleted = 0 ORDER BY sort_order ASC",
                    arguments: [doc.id]
                )
                return doc.toDomain(sections: sections)
            }
        }, draftStore: draftStore) { doc, drafts in
            doc?.withDrafts(drafts)
        }
    }

    public func observeDocumentById(_ documentId: String) -> AsyncStream<LyricsDocument?> {
        let db = self.db
        return combineWithDrafts({
            db.observeValues { database in
                guard let doc = try LyricsDocumentRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM lyrics_document WHERE id = ? AND deleted = 0",
                    arguments: [documentId]
                ) else {
                    return nil
                }
                let sections = try SectionRecord.fetchAll(
                    database,
                    sql: "SELECT * FROM section WHERE document_id = ? AND deleted = 0 ORDER BY sort_order ASC",
                    arguments: [doc.id]
                )
                return doc.toDomain(sections: sections)
            }
        }, draftStore: draftStore) { doc, drafts in
            doc?.withDrafts(drafts)
        }
    }

    public func observeUnassigned() -> AsyncStream<[LyricsDocument]> {
        let db = self.db
        return combineWithDrafts({
            db.observeValues { database in
                let docs = try LyricsDocumentRecord.fetchAll(
                    database,
                    sql: "SELECT * FROM lyrics_document WHERE song_id IS NULL AND deleted = 0 ORDER BY updated_at DESC"
                )
                guard !docs.isEmpty else { return [] }
                let docIds = docs.map(\.id)
                let placeholders = Array(repeating: "?", count: docIds.count).joined(separator: ", ")
                let allSections = try SectionRecord.fetchAll(
                    database,
                    sql: "SELECT * FROM section WHERE document_id IN (\(placeholders)) AND deleted = 0 ORDER BY sort_order ASC",
                    arguments: StatementArguments(docIds)
                )
                let grouped = Dictionary(grouping: allSections, by: \.documentId)
                return docs.map { doc in
                    doc.toDomain(sections: grouped[doc.id] ?? [])
                }
            }
        }, draftStore: draftStore) { docs, drafts in
            docs.map { $0.withDrafts(drafts) }.filter(\.hasNonEmptyText)
        }
    }

    public func getDocumentById(_ documentId: String) async -> LyricsDocument? {
        let doc: LyricsDocument? = try? await db.dbWriter.read { database in
            guard let doc = try LyricsDocumentRecord.fetchOne(
                database,
                sql: "SELECT * FROM lyrics_document WHERE id = ? AND deleted = 0",
                arguments: [documentId]
            ) else {
                return nil
            }
            let sections = try SectionRecord.fetchAll(
                database,
                sql: "SELECT * FROM section WHERE document_id = ? AND deleted = 0 ORDER BY sort_order ASC",
                arguments: [doc.id]
            )
            return doc.toDomain(sections: sections)
        }
        return doc?.withDrafts(draftStore.currentDrafts)
    }

    public func saveSectionDraft(sectionId: String, bodyText: String) {
        draftStore.putDraft(sectionId: sectionId, bodyText: bodyText, updatedAtMillis: clock.nowMillis())
    }

    public func getSectionDraft(sectionId: String) -> String? {
        draftStore.getDraft(sectionId: sectionId)?.bodyText
    }

    public func observeSectionDrafts() -> AsyncStream<[String: String]> {
        let store = draftStore
        return AsyncStream { continuation in
            let task = Task {
                for await map in store.draftsStream {
                    if Task.isCancelled { break }
                    continuation.yield(map.mapValues(\.bodyText))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    public func flushDrafts() async -> Result<Void, DomainException> {
        let pending = draftStore.currentDrafts
        if pending.isEmpty {
            return .success(())
        }
        let now = clock.nowMillis()
        let store = draftStore
        return await catchDataError {
            try await db.dbWriter.write { database in
                var touchedDocs = Set<String>()
                for (sectionId, draft) in pending {
                    if var section = try SectionRecord.fetchOne(
                        database,
                        sql: "SELECT * FROM section WHERE id = ? AND deleted = 0",
                        arguments: [sectionId]
                    ) {
                        let ts = max(now, draft.updatedAtMillis)
                        section.bodyText = draft.bodyText
                        section.sync = section.sync.touched(now: ts)
                        try section.update(database)
                        touchedDocs.insert(section.documentId)
                    }
                    if store.getDraft(sectionId: sectionId)?.bodyText == draft.bodyText {
                        store.removeDraft(sectionId: sectionId)
                    }
                }
                for docId in touchedDocs {
                    if var doc = try LyricsDocumentRecord.fetchOne(
                        database,
                        sql: "SELECT * FROM lyrics_document WHERE id = ? AND deleted = 0",
                        arguments: [docId]
                    ) {
                        doc.sync = doc.sync.touched(now: now)
                        try doc.update(database)
                    }
                }
            }
        }
    }

    public func ensureDocument(songId: String) async -> Result<LyricsDocument, DomainException> {
        let now = clock.nowMillis()
        let newDocId = ids.newId()
        let drafts = draftStore.currentDrafts
        return await catchDataError {
            try await db.dbWriter.write { database in
                if let existing = try LyricsDocumentRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM lyrics_document WHERE song_id = ? AND deleted = 0",
                    arguments: [songId]
                ) {
                    let secs = try SectionRecord.fetchAll(
                        database,
                        sql: "SELECT * FROM section WHERE document_id = ? AND deleted = 0 ORDER BY sort_order ASC",
                        arguments: [existing.id]
                    )
                    return existing.toDomain(sections: secs).withDrafts(drafts)
                }

                guard let song = try SongRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM song WHERE id = ? AND deleted = 0",
                    arguments: [songId]
                ) else {
                    throw DomainException(DataError.notFound(entity: "Song", id: songId))
                }
                let doc = LyricsDocumentRecord(
                    id: newDocId,
                    songId: songId,
                    name: song.name,
                    sync: SyncFields.create(now: now)
                )
                try doc.insert(database)
                return doc.toDomain(sections: [])
            }
        }
    }

    public func createStandalone(name: String?) async -> Result<LyricsDocument, DomainException> {
        let now = clock.nowMillis()
        let docId = ids.newId()
        let secId = ids.newId()
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        return await catchDataError {
            try await db.dbWriter.write { database in
                let resolvedName: String
                if let trimmed, !trimmed.isEmpty {
                    resolvedName = trimmed
                } else {
                    let existingNames = try String.fetchAll(
                        database,
                        sql: "SELECT name FROM lyrics_document WHERE deleted = 0 AND name != ''"
                    )
                    resolvedName = AutoIncrementNaming.nextName(
                        prefix: AutoIncrementNaming.lyricPrefix,
                        existingNames: existingNames
                    )
                }
                let doc = LyricsDocumentRecord(
                    id: docId,
                    songId: nil,
                    name: resolvedName,
                    sync: SyncFields.create(now: now)
                )
                try doc.insert(database)
                let firstSection = SectionRecord(
                    id: secId,
                    documentId: doc.id,
                    tag: SectionTag.verse.rawValue,
                    customLabel: nil,
                    number: nil,
                    bodyText: "",
                    sortOrder: 0,
                    sync: SyncFields.create(now: now)
                )
                try firstSection.insert(database)
                return doc.toDomain(sections: [firstSection])
            }
        }
    }

    public func insertSection(
        songId: String,
        tag: SectionTag,
        customLabel: String?,
        atIndex: Int?
    ) async -> Result<Section, DomainException> {
        switch await ensureDocument(songId: songId) {
        case .success(let doc):
            return await insertSectionInDocument(
                documentId: doc.id,
                tag: tag,
                customLabel: customLabel,
                atIndex: atIndex
            )
        case .failure(let error):
            return .failure(error)
        }
    }

    public func insertSectionInDocument(
        documentId: String,
        tag: SectionTag,
        customLabel: String?,
        atIndex: Int?
    ) async -> Result<Section, DomainException> {
        let now = clock.nowMillis()
        let newSectionId = ids.newId()
        return await catchDataError {
            try await db.dbWriter.write { database in
                guard var doc = try LyricsDocumentRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM lyrics_document WHERE id = ? AND deleted = 0",
                    arguments: [documentId]
                ) else {
                    throw DomainException(DataError.notFound(entity: "LyricsDocument", id: documentId))
                }
                let current = try SectionRecord.fetchAll(
                    database,
                    sql: "SELECT * FROM section WHERE document_id = ? AND deleted = 0 ORDER BY sort_order ASC",
                    arguments: [documentId]
                ).map { $0.toDomain() }

                let inserted = Section(
                    id: newSectionId,
                    documentId: documentId,
                    tag: tag,
                    customLabel: customLabel,
                    number: nil,
                    bodyText: "",
                    sortOrder: current.count,
                    meta: .create(now: now)
                )
                let reordered = SectionOrdering.renumber(
                    SectionOrdering.insert(current, section: inserted, at: atIndex ?? current.count)
                )
                for sec in reordered {
                    let record = sec.toRecord()
                    if sec.id == newSectionId {
                        try record.insert(database)
                    } else {
                        try record.update(database)
                    }
                }
                doc.sync = doc.sync.touched(now: now)
                try doc.update(database)
                return reordered.first { $0.id == newSectionId } ?? inserted
            }
        }
    }

    public func updateSectionText(sectionId: String, bodyText: String) async -> Result<Void, DomainException> {
        let now = clock.nowMillis()
        let store = draftStore
        return await catchDataError {
            try await db.dbWriter.write { database in
                guard var section = try SectionRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM section WHERE id = ? AND deleted = 0",
                    arguments: [sectionId]
                ) else {
                    throw DomainException(DataError.notFound(entity: "Section", id: sectionId))
                }
                section.bodyText = bodyText
                section.sync = section.sync.touched(now: now)
                try section.update(database)
                if var doc = try LyricsDocumentRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM lyrics_document WHERE id = ? AND deleted = 0",
                    arguments: [section.documentId]
                ) {
                    doc.sync = doc.sync.touched(now: now)
                    try doc.update(database)
                }
                if store.getDraft(sectionId: sectionId)?.bodyText == bodyText {
                    store.removeDraft(sectionId: sectionId)
                }
            }
        }
    }

    public func updateSectionTag(
        sectionId: String,
        tag: SectionTag,
        customLabel: String?
    ) async -> Result<Void, DomainException> {
        let now = clock.nowMillis()
        let store = draftStore
        return await catchDataError {
            try await db.dbWriter.write { database in
                guard let target = try SectionRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM section WHERE id = ? AND deleted = 0",
                    arguments: [sectionId]
                ) else {
                    throw DomainException(DataError.notFound(entity: "Section", id: sectionId))
                }
                let records = try SectionRecord.fetchAll(
                    database,
                    sql: "SELECT * FROM section WHERE document_id = ? AND deleted = 0 ORDER BY sort_order ASC",
                    arguments: [target.documentId]
                )
                let current: [Section] = records.map { rec in
                    var domain = rec.toDomain()
                    if let draft = store.getDraft(sectionId: rec.id) {
                        domain.bodyText = draft.bodyText
                    }
                    if rec.id == sectionId {
                        domain.tag = tag
                        domain.customLabel = (tag == .custom) ? customLabel : nil
                        domain.meta = rec.sync.touched(now: now).toMeta()
                    }
                    return domain
                }
                let renumbered = SectionOrdering.renumber(current)
                for sec in renumbered {
                    try sec.toRecord().update(database)
                }
                if var doc = try LyricsDocumentRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM lyrics_document WHERE id = ? AND deleted = 0",
                    arguments: [target.documentId]
                ) {
                    doc.sync = doc.sync.touched(now: now)
                    try doc.update(database)
                }
            }
        }
    }

    public func moveSection(sectionId: String, toIndex: Int) async -> Result<Void, DomainException> {
        await catchDataError {
            try await db.dbWriter.write { database in
                guard let target = try SectionRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM section WHERE id = ? AND deleted = 0",
                    arguments: [sectionId]
                ) else {
                    throw DomainException(DataError.notFound(entity: "Section", id: sectionId))
                }
                let current = try SectionRecord.fetchAll(
                    database,
                    sql: "SELECT * FROM section WHERE document_id = ? AND deleted = 0 ORDER BY sort_order ASC",
                    arguments: [target.documentId]
                ).map { $0.toDomain() }
                let renumbered = SectionOrdering.renumber(
                    SectionOrdering.move(current, sectionId: sectionId, toIndex: toIndex)
                )
                for sec in renumbered {
                    try database.execute(
                        sql: "UPDATE section SET sort_order = ?, number = ? WHERE id = ?",
                        arguments: [sec.sortOrder, sec.number, sec.id]
                    )
                }
            }
        }
    }

    public func deleteSection(sectionId: String) async -> Result<Void, DomainException> {
        let now = clock.nowMillis()
        let store = draftStore
        store.removeDraft(sectionId: sectionId)
        return await catchDataError {
            try await db.dbWriter.write { database in
                guard var target = try SectionRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM section WHERE id = ? AND deleted = 0",
                    arguments: [sectionId]
                ) else {
                    throw DomainException(DataError.notFound(entity: "Section", id: sectionId))
                }
                target.sync = target.sync.softDeleted(now: now)
                try target.update(database)

                let remaining = try SectionRecord.fetchAll(
                    database,
                    sql: "SELECT * FROM section WHERE document_id = ? AND deleted = 0 ORDER BY sort_order ASC",
                    arguments: [target.documentId]
                ).map { rec -> Section in
                    var domain = rec.toDomain()
                    if let draft = store.getDraft(sectionId: rec.id) {
                        domain.bodyText = draft.bodyText
                    }
                    return domain
                }
                let normalized = SectionOrdering.renumber(SectionOrdering.normalize(remaining))
                for sec in normalized {
                    try sec.toRecord().update(database)
                }
                if var doc = try LyricsDocumentRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM lyrics_document WHERE id = ? AND deleted = 0",
                    arguments: [target.documentId]
                ) {
                    doc.sync = doc.sync.touched(now: now)
                    try doc.update(database)
                }
            }
        }
    }

    public func renameDocument(documentId: String, name: String) async -> Result<Void, DomainException> {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return domainFailure(DataError.invalidInput(reason: "Give the lyrics a name."))
        }
        let now = clock.nowMillis()
        return await catchDataError {
            try await db.dbWriter.write { database in
                guard var doc = try LyricsDocumentRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM lyrics_document WHERE id = ? AND deleted = 0",
                    arguments: [documentId]
                ) else {
                    throw DomainException(DataError.notFound(entity: "LyricsDocument", id: documentId))
                }
                doc.name = trimmed
                doc.sync = doc.sync.touched(now: now)
                try doc.update(database)
            }
        }
    }

    public func assignToSong(documentId: String, songId: String) async -> Result<Void, DomainException> {
        _ = await flushDrafts()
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
                guard var sourceDoc = try LyricsDocumentRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM lyrics_document WHERE id = ? AND deleted = 0",
                    arguments: [documentId]
                ) else {
                    throw DomainException(DataError.notFound(entity: "LyricsDocument", id: documentId))
                }
                if sourceDoc.songId == songId {
                    return
                }

                if var existingTarget = try LyricsDocumentRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM lyrics_document WHERE song_id = ? AND deleted = 0",
                    arguments: [songId]
                ) {
                    let targetSecs = try SectionRecord.fetchAll(
                        database,
                        sql: "SELECT * FROM section WHERE document_id = ? AND deleted = 0 ORDER BY sort_order ASC",
                        arguments: [existingTarget.id]
                    )
                    let sourceSecs = try SectionRecord.fetchAll(
                        database,
                        sql: "SELECT * FROM section WHERE document_id = ? AND deleted = 0 ORDER BY sort_order ASC",
                        arguments: [sourceDoc.id]
                    )
                    let nonEmptyTarget = targetSecs.filter { !$0.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    let blankTarget = targetSecs.filter { $0.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    let nonEmptyRaw = sourceSecs.filter { !$0.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    let nonEmptySource = nonEmptyRaw.isEmpty ? Array(sourceSecs.prefix(1)) : nonEmptyRaw
                    let keptIds = Set(nonEmptySource.map(\.id))
                    let blankSource = sourceSecs.filter { !keptIds.contains($0.id) }

                    if !nonEmptySource.isEmpty && !blankTarget.isEmpty {
                        for var blank in blankTarget {
                            blank.sync = blank.sync.softDeleted(now: now)
                            try blank.update(database)
                        }
                    }
                    for var blank in blankSource {
                        blank.sync = blank.sync.softDeleted(now: now)
                        try blank.update(database)
                    }

                    let keptTarget = nonEmptySource.isEmpty ? targetSecs : nonEmptyTarget
                    let movedSource = nonEmptySource.map { sec -> SectionRecord in
                        var copy = sec
                        copy.documentId = existingTarget.id
                        copy.sync = copy.sync.touched(now: now)
                        return copy
                    }
                    let combined = (keptTarget + movedSource).enumerated().map { idx, sec -> Section in
                        var domain = sec.toDomain()
                        domain.sortOrder = idx
                        return domain
                    }
                    let renumbered = SectionOrdering.renumber(combined)
                    for sec in renumbered {
                        try sec.toRecord().update(database)
                    }

                    existingTarget.sync = existingTarget.sync.touched(now: now)
                    try existingTarget.update(database)

                    sourceDoc.songId = nil
                    sourceDoc.sync = sourceDoc.sync.softDeleted(now: now)
                    try sourceDoc.update(database)
                } else {
                    sourceDoc.songId = songId
                    sourceDoc.sync = sourceDoc.sync.touched(now: now)
                    try sourceDoc.update(database)
                    let secs = try SectionRecord.fetchAll(
                        database,
                        sql: "SELECT * FROM section WHERE document_id = ? AND deleted = 0 ORDER BY sort_order ASC",
                        arguments: [sourceDoc.id]
                    )
                    for var sec in secs {
                        sec.sync = sec.sync.touched(now: now)
                        try sec.update(database)
                    }
                }

                song.sync = song.sync.touched(now: now)
                try song.update(database)
            }
        }
    }

    public func deleteDocument(documentId: String) async -> Result<Void, DomainException> {
        let now = clock.nowMillis()
        let store = draftStore
        return await catchDataError {
            try await db.dbWriter.write { database in
                guard var doc = try LyricsDocumentRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM lyrics_document WHERE id = ? AND deleted = 0",
                    arguments: [documentId]
                ) else {
                    return
                }
                let secs = try SectionRecord.fetchAll(
                    database,
                    sql: "SELECT * FROM section WHERE document_id = ? AND deleted = 0 ORDER BY sort_order ASC",
                    arguments: [doc.id]
                )
                store.removeDrafts(secs.map(\.id))
                for var sec in secs {
                    sec.sync = sec.sync.softDeleted(now: now)
                    try sec.update(database)
                }
                doc.songId = nil
                doc.sync = doc.sync.softDeleted(now: now)
                try doc.update(database)
            }
        }
    }
}
