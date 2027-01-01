import Foundation
import SongPadModel

public final class FakeLyricsRepository: LyricsRepository, @unchecked Sendable {
    public let store: InMemoryStore

    public init(store: InMemoryStore = InMemoryStore()) {
        self.store = store
    }

    public func observeDocument(songId: String) -> AsyncStream<LyricsDocument?> {
        let store = self.store
        return combineChannels(store.documents, store.sectionDrafts) { docs, drafts in
            let found = docs[songId] ?? docs.values.first { $0.songId == songId && !$0.meta.deleted }
            return found?.withDrafts(drafts)
        }
    }

    public func observeDocumentById(_ documentId: String) -> AsyncStream<LyricsDocument?> {
        let store = self.store
        return combineChannels(store.documents, store.sectionDrafts) { docs, drafts in
            docs.values.first { $0.id == documentId && !$0.meta.deleted }?.withDrafts(drafts)
        }
    }

    public func observeUnassigned() -> AsyncStream<[LyricsDocument]> {
        let store = self.store
        return combineChannels(store.documents, store.sectionDrafts) { docs, drafts in
            docs.values
                .filter { $0.songId == nil && !$0.meta.deleted }
                .map { $0.withDrafts(drafts) }
                .filter(\.hasNonEmptyText)
                .sorted { $0.meta.updatedAt > $1.meta.updatedAt }
        }
    }

    public func getDocumentById(_ documentId: String) async -> LyricsDocument? {
        store.documents.value.values
            .first { $0.id == documentId && !$0.meta.deleted }?
            .withDrafts(store.sectionDrafts.value)
    }

    public func saveSectionDraft(sectionId: String, bodyText: String) {
        let now = store.clock.nowMillis()
        store.sectionDrafts.update { current in
            var copy = current
            copy[sectionId] = SectionDraft(sectionId: sectionId, bodyText: bodyText, updatedAtMillis: now)
            return copy
        }
    }

    public func getSectionDraft(sectionId: String) -> String? {
        store.sectionDrafts.value[sectionId]?.bodyText
    }

    public func observeSectionDrafts() -> AsyncStream<[String: String]> {
        mapChannel(store.sectionDrafts) { drafts in
            drafts.mapValues(\.bodyText)
        }
    }

    public func flushDrafts() async -> Result<Void, DomainException> {
        let pending = store.sectionDrafts.value
        for (sectionId, draft) in pending {
            _ = mutateSection(sectionId) { sec in
                var copy = sec
                copy.bodyText = draft.bodyText
                return copy
            }
            if store.sectionDrafts.value[sectionId]?.bodyText == draft.bodyText {
                store.sectionDrafts.update { current in
                    var copy = current
                    copy.removeValue(forKey: sectionId)
                    return copy
                }
            }
        }
        return .success(())
    }

    public func ensureDocument(songId: String) async -> Result<LyricsDocument, DomainException> {
        if let existing = store.documents.value[songId], !existing.meta.deleted {
            return .success(existing.withDrafts(store.sectionDrafts.value))
        }
        if let found = store.documents.value.values.first(where: { $0.songId == songId && !$0.meta.deleted }) {
            return .success(found.withDrafts(store.sectionDrafts.value))
        }
        let doc = LyricsDocument(id: store.ids.newId(), songId: songId, sections: [], meta: .create(now: store.clock.nowMillis()))
        store.documents.update { current in
            var copy = current
            copy[songId] = doc
            return copy
        }
        return .success(doc)
    }

    public func createStandalone(name: String?) async -> Result<LyricsDocument, DomainException> {
        let now = store.clock.nowMillis()
        let existingNames = store.documents.value.values.filter { !$0.meta.deleted }.map(\.name)
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName: String
        if let trimmed, !trimmed.isEmpty {
            resolvedName = trimmed
        } else {
            resolvedName = AutoIncrementNaming.nextName(prefix: AutoIncrementNaming.lyricPrefix, existingNames: existingNames)
        }
        let docId = store.ids.newId()
        let firstSection = Section(
            id: store.ids.newId(),
            documentId: docId,
            tag: .verse,
            customLabel: nil,
            number: nil,
            bodyText: "",
            sortOrder: 0,
            meta: .create(now: now)
        )
        let doc = LyricsDocument(id: docId, songId: nil, sections: [firstSection], meta: .create(now: now), name: resolvedName)
        store.documents.update { current in
            var copy = current
            copy[doc.id] = doc
            return copy
        }
        return .success(doc)
    }

    public func insertSection(songId: String, tag: SectionTag, customLabel: String?, atIndex: Int?) async -> Result<Section, DomainException> {
        let doc: LyricsDocument
        switch await ensureDocument(songId: songId) {
        case .success(let d): doc = d
        case .failure(let e): return .failure(e)
        }
        let now = store.clock.nowMillis()
        let section = Section(
            id: store.ids.newId(),
            documentId: doc.id,
            tag: tag,
            customLabel: customLabel,
            number: nil,
            bodyText: "",
            sortOrder: doc.sections.count,
            meta: .create(now: now)
        )
        let sections = SectionOrdering.renumber(SectionOrdering.insert(doc.sections, section: section, at: atIndex ?? doc.sections.count))
        var updatedDoc = doc
        updatedDoc.sections = sections
        updatedDoc.meta = doc.meta.touched(now: now)
        store.documents.update { current in
            var copy = current
            copy[songId] = updatedDoc
            return copy
        }
        return .success(sections.first { $0.id == section.id }!)
    }

    public func insertSectionInDocument(documentId: String, tag: SectionTag, customLabel: String?, atIndex: Int?) async -> Result<Section, DomainException> {
        guard let (key, doc) = findByDocId(documentId) else {
            return domainFailure(DataError.notFound(entity: "LyricsDocument", id: documentId))
        }
        let now = store.clock.nowMillis()
        let section = Section(
            id: store.ids.newId(),
            documentId: doc.id,
            tag: tag,
            customLabel: customLabel,
            number: nil,
            bodyText: "",
            sortOrder: doc.sections.count,
            meta: .create(now: now)
        )
        let sections = SectionOrdering.renumber(SectionOrdering.insert(doc.sections, section: section, at: atIndex ?? doc.sections.count))
        var updatedDoc = doc
        updatedDoc.sections = sections
        updatedDoc.meta = doc.meta.touched(now: now)
        store.documents.update { current in
            var copy = current
            copy[key] = updatedDoc
            return copy
        }
        return .success(sections.first { $0.id == section.id }!)
    }

    public func updateSectionText(sectionId: String, bodyText: String) async -> Result<Void, DomainException> {
        let result = mutateSection(sectionId) { sec in
            var copy = sec
            copy.bodyText = bodyText
            return copy
        }
        if store.sectionDrafts.value[sectionId]?.bodyText == bodyText {
            store.sectionDrafts.update { current in
                var copy = current
                copy.removeValue(forKey: sectionId)
                return copy
            }
        }
        return result
    }

    public func updateSectionTag(sectionId: String, tag: SectionTag, customLabel: String?) async -> Result<Void, DomainException> {
        guard let (key, doc) = find(sectionId) else {
            return domainFailure(DataError.notFound(entity: "Section", id: sectionId))
        }
        let now = store.clock.nowMillis()
        let updatedSections = doc.sections.map { sec -> Section in
            guard sec.id == sectionId else { return sec }
            var copy = sec
            copy.tag = tag
            copy.customLabel = (tag == .custom) ? customLabel : nil
            copy.meta = sec.meta.touched(now: now)
            return copy
        }
        let renumbered = SectionOrdering.renumber(updatedSections)
        var updatedDoc = doc
        updatedDoc.sections = renumbered
        updatedDoc.meta = doc.meta.touched(now: now)
        store.documents.update { current in
            var copy = current
            copy[key] = updatedDoc
            return copy
        }
        return .success(())
    }

    public func moveSection(sectionId: String, toIndex: Int) async -> Result<Void, DomainException> {
        guard let (key, doc) = find(sectionId) else {
            return domainFailure(DataError.notFound(entity: "Section", id: sectionId))
        }
        let moved = SectionOrdering.renumber(SectionOrdering.move(doc.sections, sectionId: sectionId, toIndex: toIndex))
        var updatedDoc = doc
        updatedDoc.sections = moved
        store.documents.update { current in
            var copy = current
            copy[key] = updatedDoc
            return copy
        }
        return .success(())
    }

    public func deleteSection(sectionId: String) async -> Result<Void, DomainException> {
        guard let (key, doc) = find(sectionId) else {
            return domainFailure(DataError.notFound(entity: "Section", id: sectionId))
        }
        store.sectionDrafts.update { current in
            var copy = current
            copy.removeValue(forKey: sectionId)
            return copy
        }
        let remaining = SectionOrdering.renumber(SectionOrdering.normalize(doc.sections.filter { $0.id != sectionId }))
        var updatedDoc = doc
        updatedDoc.sections = remaining
        store.documents.update { current in
            var copy = current
            copy[key] = updatedDoc
            return copy
        }
        return .success(())
    }

    public func renameDocument(documentId: String, name: String) async -> Result<Void, DomainException> {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return domainFailure(DataError.invalidInput(reason: "Give the lyrics a name."))
        }
        guard let (key, doc) = findByDocId(documentId) else {
            return domainFailure(DataError.notFound(entity: "LyricsDocument", id: documentId))
        }
        let now = store.clock.nowMillis()
        var updatedDoc = doc
        updatedDoc.name = trimmed
        updatedDoc.meta = doc.meta.touched(now: now)
        store.documents.update { current in
            var copy = current
            copy[key] = updatedDoc
            return copy
        }
        return .success(())
    }

    public func assignToSong(documentId: String, songId: String) async -> Result<Void, DomainException> {
        _ = await flushDrafts()
        guard let (sourceKey, sourceDoc) = findByDocId(documentId) else {
            return domainFailure(DataError.notFound(entity: "LyricsDocument", id: documentId))
        }
        if sourceDoc.songId == songId { return .success(()) }
        let now = store.clock.nowMillis()
        let existingTarget = store.documents.value[songId].flatMap { $0.meta.deleted ? nil : $0 }
        let nonEmpty = sourceDoc.sections.filter { !$0.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let nonEmptySource = nonEmpty.isEmpty ? Array(sourceDoc.sections.prefix(1)) : nonEmpty

        if let existingTarget {
            let keptTarget = existingTarget.sections.filter { !$0.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            let movedSecs = nonEmptySource.map { sec -> Section in
                Section(
                    id: sec.id,
                    documentId: existingTarget.id,
                    tag: sec.tag,
                    customLabel: sec.customLabel,
                    number: sec.number,
                    bodyText: sec.bodyText,
                    sortOrder: sec.sortOrder,
                    meta: sec.meta.touched(now: now)
                )
            }
            let combined = (keptTarget + movedSecs).enumerated().map { idx, sec -> Section in
                var copy = sec
                copy.sortOrder = idx
                return copy
            }
            var updatedTarget = existingTarget
            updatedTarget.sections = SectionOrdering.renumber(combined)
            updatedTarget.meta = existingTarget.meta.touched(now: now)
            store.documents.update { current in
                var copy = current
                copy.removeValue(forKey: sourceKey)
                copy[songId] = updatedTarget
                return copy
            }
        } else {
            var moved = sourceDoc
            moved.songId = songId
            moved.sections = SectionOrdering.renumber(SectionOrdering.normalize(nonEmptySource))
            moved.meta = sourceDoc.meta.touched(now: now)
            store.documents.update { current in
                var copy = current
                copy.removeValue(forKey: sourceKey)
                copy[songId] = moved
                return copy
            }
        }
        return .success(())
    }

    public func deleteDocument(documentId: String) async -> Result<Void, DomainException> {
        guard let (key, doc) = findByDocId(documentId) else {
            return .success(())
        }
        let secIds = Set(doc.sections.map(\.id))
        store.sectionDrafts.update { current in
            var copy = current
            for id in secIds { copy.removeValue(forKey: id) }
            return copy
        }
        store.documents.update { current in
            var copy = current
            copy.removeValue(forKey: key)
            return copy
        }
        return .success(())
    }

    private func findByDocId(_ documentId: String) -> (String, LyricsDocument)? {
        for (key, doc) in store.documents.value where doc.id == documentId && !doc.meta.deleted {
            return (key, doc)
        }
        return nil
    }

    private func find(_ sectionId: String) -> (String, LyricsDocument)? {
        for (key, doc) in store.documents.value where !doc.meta.deleted && doc.sections.contains(where: { $0.id == sectionId }) {
            return (key, doc)
        }
        return nil
    }

    private func mutateSection(_ sectionId: String, _ transform: (Section) -> Section) -> Result<Void, DomainException> {
        guard let (key, doc) = find(sectionId) else {
            return domainFailure(DataError.notFound(entity: "Section", id: sectionId))
        }
        let now = store.clock.nowMillis()
        var updatedDoc = doc
        updatedDoc.sections = doc.sections.map { sec in
            guard sec.id == sectionId else { return sec }
            var next = transform(sec)
            next.meta = next.meta.touched(now: now)
            return next
        }
        updatedDoc.meta = doc.meta.touched(now: now)
        store.documents.update { current in
            var copy = current
            copy[key] = updatedDoc
            return copy
        }
        return .success(())
    }
}

public final class FakeNoteRepository: NoteRepository, @unchecked Sendable {
    public let store: InMemoryStore

    public init(store: InMemoryStore = InMemoryStore()) {
        self.store = store
    }

    public func observeForSong(songId: String) -> AsyncStream<[Note]> {
        mapChannel(store.notes) { map in
            map.values
                .filter { $0.songId == songId && !$0.meta.deleted }
                .sorted { $0.meta.createdAt < $1.meta.createdAt }
        }
    }

    public func create(draft: NoteDraft) async -> Result<Note, DomainException> {
        if let err = NoteValidation.validate(draft) {
            return domainFailure(err)
        }
        let id = draft.id ?? store.ids.newId()
        let note = Note(
            id: id,
            songId: draft.songId,
            bodyText: draft.bodyText,
            voiceTakeId: draft.voiceTakeId,
            mediaUri: draft.mediaUri,
            sectionRefId: draft.sectionRefId,
            takeRefId: draft.takeRefId,
            meta: .create(now: store.clock.nowMillis())
        )
        store.notes.update { current in
            var copy = current
            copy[note.id] = note
            return copy
        }
        return .success(note)
    }

    public func update(noteId: String, bodyText: String) async -> Result<Void, DomainException> {
        guard var note = store.notes.value[noteId] else {
            return domainFailure(DataError.notFound(entity: "Note", id: noteId))
        }
        guard NoteValidation.hasContent(bodyText: bodyText, voiceTakeId: note.voiceTakeId, mediaUri: note.mediaUri) else {
            return domainFailure(DataError.invalidInput(reason: "A note needs text, a voice note, or an attachment."))
        }
        note.bodyText = bodyText
        note.meta = note.meta.touched(now: store.clock.nowMillis())
        store.notes.update { current in
            var copy = current
            copy[noteId] = note
            return copy
        }
        return .success(())
    }

    public func softDelete(noteId: String) async -> Result<Void, DomainException> {
        guard var note = store.notes.value[noteId] else {
            return domainFailure(DataError.notFound(entity: "Note", id: noteId))
        }
        note.meta = note.meta.softDeleted(now: store.clock.nowMillis())
        store.notes.update { current in
            var copy = current
            copy[noteId] = note
            return copy
        }
        return .success(())
    }
}
