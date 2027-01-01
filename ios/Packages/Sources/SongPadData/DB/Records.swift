import Foundation
import GRDB
import SongPadModel

struct SyncFields: Sendable, Equatable {
    var createdAt: Int64
    var updatedAt: Int64
    var deleted: Int
    var deletedAt: Int64?
    var syncState: String
    var revision: Int64

    static func create(now: Int64) -> SyncFields {
        SyncFields(
            createdAt: now,
            updatedAt: now,
            deleted: 0,
            deletedAt: nil,
            syncState: SyncState.localOnly.rawValue,
            revision: 1
        )
    }

    init(
        createdAt: Int64,
        updatedAt: Int64,
        deleted: Int = 0,
        deletedAt: Int64? = nil,
        syncState: String = SyncState.localOnly.rawValue,
        revision: Int64 = 1
    ) {
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deleted = deleted
        self.deletedAt = deletedAt
        self.syncState = syncState
        self.revision = revision
    }

    init(meta: SyncMeta) {
        self.createdAt = meta.createdAt
        self.updatedAt = meta.updatedAt
        self.deleted = meta.deleted ? 1 : 0
        self.deletedAt = meta.deletedAt
        self.syncState = meta.syncState.rawValue
        self.revision = meta.revision
    }

    func toMeta() -> SyncMeta {
        SyncMeta(
            createdAt: createdAt,
            updatedAt: updatedAt,
            deleted: deleted == 1,
            deletedAt: deletedAt,
            syncState: SyncState(rawValue: syncState) ?? .localOnly,
            revision: revision
        )
    }

    func touched(now: Int64) -> SyncFields {
        SyncFields(
            createdAt: createdAt,
            updatedAt: now,
            deleted: deleted,
            deletedAt: deletedAt,
            syncState: syncState,
            revision: revision + 1
        )
    }

    func softDeleted(now: Int64) -> SyncFields {
        SyncFields(
            createdAt: createdAt,
            updatedAt: now,
            deleted: 1,
            deletedAt: now,
            syncState: syncState,
            revision: revision + 1
        )
    }
}

struct SongRecord: Codable, FetchableRecord, PersistableRecord, Sendable, Equatable {
    static let databaseTableName = "song"

    var id: String
    var name: String
    var status: String
    var isFavorite: Int
    var createdAt: Int64
    var updatedAt: Int64
    var deleted: Int
    var deletedAt: Int64?
    var syncState: String
    var revision: Int64

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case status
        case isFavorite = "is_favorite"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deleted
        case deletedAt = "deleted_at"
        case syncState = "sync_state"
        case revision
    }

    var sync: SyncFields {
        get {
            SyncFields(
                createdAt: createdAt,
                updatedAt: updatedAt,
                deleted: deleted,
                deletedAt: deletedAt,
                syncState: syncState,
                revision: revision
            )
        }
        set {
            createdAt = newValue.createdAt
            updatedAt = newValue.updatedAt
            deleted = newValue.deleted
            deletedAt = newValue.deletedAt
            syncState = newValue.syncState
            revision = newValue.revision
        }
    }

    init(id: String, name: String, status: String, isFavorite: Int = 0, sync: SyncFields) {
        self.id = id
        self.name = name
        self.status = status
        self.isFavorite = isFavorite
        self.createdAt = sync.createdAt
        self.updatedAt = sync.updatedAt
        self.deleted = sync.deleted
        self.deletedAt = sync.deletedAt
        self.syncState = sync.syncState
        self.revision = sync.revision
    }

    func toDomain(takeCount: Int = 0, sectionCount: Int = 0) -> Song {
        Song(
            id: id,
            name: name,
            status: SongStatus(rawValue: status) ?? .ongoing,
            isFavorite: isFavorite == 1,
            meta: sync.toMeta(),
            takeCount: takeCount,
            sectionCount: sectionCount
        )
    }
}

struct TakeRecord: Codable, FetchableRecord, PersistableRecord, Sendable, Equatable {
    static let databaseTableName = "take"

    var id: String
    var songId: String?
    var name: String
    var type: String
    var status: String
    var durationMs: Int64
    var audioAssetId: String?
    var midiAssetId: String?
    var createdAt: Int64
    var updatedAt: Int64
    var deleted: Int
    var deletedAt: Int64?
    var syncState: String
    var revision: Int64

    enum CodingKeys: String, CodingKey {
        case id
        case songId = "song_id"
        case name
        case type
        case status
        case durationMs = "duration_ms"
        case audioAssetId = "audio_asset_id"
        case midiAssetId = "midi_asset_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deleted
        case deletedAt = "deleted_at"
        case syncState = "sync_state"
        case revision
    }

    var sync: SyncFields {
        get {
            SyncFields(
                createdAt: createdAt,
                updatedAt: updatedAt,
                deleted: deleted,
                deletedAt: deletedAt,
                syncState: syncState,
                revision: revision
            )
        }
        set {
            createdAt = newValue.createdAt
            updatedAt = newValue.updatedAt
            deleted = newValue.deleted
            deletedAt = newValue.deletedAt
            syncState = newValue.syncState
            revision = newValue.revision
        }
    }

    init(
        id: String,
        songId: String?,
        name: String,
        type: String,
        status: String,
        durationMs: Int64,
        audioAssetId: String?,
        midiAssetId: String?,
        sync: SyncFields
    ) {
        self.id = id
        self.songId = songId
        self.name = name
        self.type = type
        self.status = status
        self.durationMs = durationMs
        self.audioAssetId = audioAssetId
        self.midiAssetId = midiAssetId
        self.createdAt = sync.createdAt
        self.updatedAt = sync.updatedAt
        self.deleted = sync.deleted
        self.deletedAt = sync.deletedAt
        self.syncState = sync.syncState
        self.revision = sync.revision
    }

    func toDomain(audio: AudioAssetRecord?, midi: MidiAssetRecord?) -> Take {
        Take(
            id: id,
            songId: songId,
            name: name,
            type: TakeType(rawValue: type) ?? .voice,
            status: TakeStatus(rawValue: status) ?? .failed,
            durationMs: durationMs,
            audio: audio?.toDomain(),
            midi: midi?.toDomain(),
            meta: sync.toMeta()
        )
    }
}

struct AudioAssetRecord: Codable, FetchableRecord, PersistableRecord, Sendable, Equatable {
    static let databaseTableName = "audio_asset"

    var id: String
    var takeId: String
    var relativePath: String
    var mimeType: String
    var sampleRate: Int
    var bitDepth: Int
    var byteSize: Int64
    var peaksPath: String?
    var createdAt: Int64
    var updatedAt: Int64
    var deleted: Int
    var deletedAt: Int64?
    var syncState: String
    var revision: Int64

    enum CodingKeys: String, CodingKey {
        case id
        case takeId = "take_id"
        case relativePath = "relative_path"
        case mimeType = "mime_type"
        case sampleRate = "sample_rate"
        case bitDepth = "bit_depth"
        case byteSize = "byte_size"
        case peaksPath = "peaks_path"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deleted
        case deletedAt = "deleted_at"
        case syncState = "sync_state"
        case revision
    }

    var sync: SyncFields {
        get {
            SyncFields(
                createdAt: createdAt,
                updatedAt: updatedAt,
                deleted: deleted,
                deletedAt: deletedAt,
                syncState: syncState,
                revision: revision
            )
        }
        set {
            createdAt = newValue.createdAt
            updatedAt = newValue.updatedAt
            deleted = newValue.deleted
            deletedAt = newValue.deletedAt
            syncState = newValue.syncState
            revision = newValue.revision
        }
    }

    init(
        id: String,
        takeId: String,
        relativePath: String,
        mimeType: String,
        sampleRate: Int,
        bitDepth: Int,
        byteSize: Int64,
        peaksPath: String?,
        sync: SyncFields
    ) {
        self.id = id
        self.takeId = takeId
        self.relativePath = relativePath
        self.mimeType = mimeType
        self.sampleRate = sampleRate
        self.bitDepth = bitDepth
        self.byteSize = byteSize
        self.peaksPath = peaksPath
        self.createdAt = sync.createdAt
        self.updatedAt = sync.updatedAt
        self.deleted = sync.deleted
        self.deletedAt = sync.deletedAt
        self.syncState = sync.syncState
        self.revision = sync.revision
    }

    func toDomain() -> AudioAsset {
        AudioAsset(
            id: id,
            takeId: takeId,
            relativePath: relativePath,
            mimeType: mimeType,
            sampleRate: sampleRate,
            bitDepth: bitDepth,
            byteSize: byteSize,
            peaksPath: peaksPath
        )
    }
}

struct MidiAssetRecord: Codable, FetchableRecord, PersistableRecord, Sendable, Equatable {
    static let databaseTableName = "midi_asset"

    var id: String
    var takeId: String
    var relativePath: String
    var ppq: Int
    var byteSize: Int64
    var eventCount: Int
    var createdAt: Int64
    var updatedAt: Int64
    var deleted: Int
    var deletedAt: Int64?
    var syncState: String
    var revision: Int64

    enum CodingKeys: String, CodingKey {
        case id
        case takeId = "take_id"
        case relativePath = "relative_path"
        case ppq
        case byteSize = "byte_size"
        case eventCount = "event_count"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deleted
        case deletedAt = "deleted_at"
        case syncState = "sync_state"
        case revision
    }

    var sync: SyncFields {
        get {
            SyncFields(
                createdAt: createdAt,
                updatedAt: updatedAt,
                deleted: deleted,
                deletedAt: deletedAt,
                syncState: syncState,
                revision: revision
            )
        }
        set {
            createdAt = newValue.createdAt
            updatedAt = newValue.updatedAt
            deleted = newValue.deleted
            deletedAt = newValue.deletedAt
            syncState = newValue.syncState
            revision = newValue.revision
        }
    }

    init(
        id: String,
        takeId: String,
        relativePath: String,
        ppq: Int,
        byteSize: Int64,
        eventCount: Int = 0,
        sync: SyncFields
    ) {
        self.id = id
        self.takeId = takeId
        self.relativePath = relativePath
        self.ppq = ppq
        self.byteSize = byteSize
        self.eventCount = eventCount
        self.createdAt = sync.createdAt
        self.updatedAt = sync.updatedAt
        self.deleted = sync.deleted
        self.deletedAt = sync.deletedAt
        self.syncState = sync.syncState
        self.revision = sync.revision
    }

    func toDomain() -> MidiAsset {
        MidiAsset(
            id: id,
            takeId: takeId,
            relativePath: relativePath,
            ppq: ppq,
            byteSize: byteSize,
            eventCount: eventCount
        )
    }
}

struct LyricsDocumentRecord: Codable, FetchableRecord, PersistableRecord, Sendable, Equatable {
    static let databaseTableName = "lyrics_document"

    var id: String
    var songId: String?
    var name: String
    var createdAt: Int64
    var updatedAt: Int64
    var deleted: Int
    var deletedAt: Int64?
    var syncState: String
    var revision: Int64

    enum CodingKeys: String, CodingKey {
        case id
        case songId = "song_id"
        case name
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deleted
        case deletedAt = "deleted_at"
        case syncState = "sync_state"
        case revision
    }

    var sync: SyncFields {
        get {
            SyncFields(
                createdAt: createdAt,
                updatedAt: updatedAt,
                deleted: deleted,
                deletedAt: deletedAt,
                syncState: syncState,
                revision: revision
            )
        }
        set {
            createdAt = newValue.createdAt
            updatedAt = newValue.updatedAt
            deleted = newValue.deleted
            deletedAt = newValue.deletedAt
            syncState = newValue.syncState
            revision = newValue.revision
        }
    }

    init(id: String, songId: String?, name: String = "", sync: SyncFields) {
        self.id = id
        self.songId = songId
        self.name = name
        self.createdAt = sync.createdAt
        self.updatedAt = sync.updatedAt
        self.deleted = sync.deleted
        self.deletedAt = sync.deletedAt
        self.syncState = sync.syncState
        self.revision = sync.revision
    }

    func toDomain(sections: [SectionRecord]) -> LyricsDocument {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return LyricsDocument(
            id: id,
            songId: songId,
            sections: sections.map { $0.toDomain() },
            meta: sync.toMeta(),
            name: trimmedName.isEmpty ? "Lyrics" : name
        )
    }
}

struct SectionRecord: Codable, FetchableRecord, PersistableRecord, Sendable, Equatable {
    static let databaseTableName = "section"

    var id: String
    var documentId: String
    var tag: String
    var customLabel: String?
    var number: Int?
    var bodyText: String
    var sortOrder: Int
    var createdAt: Int64
    var updatedAt: Int64
    var deleted: Int
    var deletedAt: Int64?
    var syncState: String
    var revision: Int64

    enum CodingKeys: String, CodingKey {
        case id
        case documentId = "document_id"
        case tag
        case customLabel = "custom_label"
        case number
        case bodyText = "body_text"
        case sortOrder = "sort_order"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deleted
        case deletedAt = "deleted_at"
        case syncState = "sync_state"
        case revision
    }

    var sync: SyncFields {
        get {
            SyncFields(
                createdAt: createdAt,
                updatedAt: updatedAt,
                deleted: deleted,
                deletedAt: deletedAt,
                syncState: syncState,
                revision: revision
            )
        }
        set {
            createdAt = newValue.createdAt
            updatedAt = newValue.updatedAt
            deleted = newValue.deleted
            deletedAt = newValue.deletedAt
            syncState = newValue.syncState
            revision = newValue.revision
        }
    }

    init(
        id: String,
        documentId: String,
        tag: String,
        customLabel: String?,
        number: Int?,
        bodyText: String,
        sortOrder: Int,
        sync: SyncFields
    ) {
        self.id = id
        self.documentId = documentId
        self.tag = tag
        self.customLabel = customLabel
        self.number = number
        self.bodyText = bodyText
        self.sortOrder = sortOrder
        self.createdAt = sync.createdAt
        self.updatedAt = sync.updatedAt
        self.deleted = sync.deleted
        self.deletedAt = sync.deletedAt
        self.syncState = sync.syncState
        self.revision = sync.revision
    }

    func toDomain() -> Section {
        Section(
            id: id,
            documentId: documentId,
            tag: SectionTag.fromStored(tag),
            customLabel: customLabel,
            number: number,
            bodyText: bodyText,
            sortOrder: sortOrder,
            meta: sync.toMeta()
        )
    }
}

extension Section {
    func toRecord() -> SectionRecord {
        SectionRecord(
            id: id,
            documentId: documentId,
            tag: tag.rawValue,
            customLabel: customLabel,
            number: number,
            bodyText: bodyText,
            sortOrder: sortOrder,
            sync: SyncFields(meta: meta)
        )
    }
}

struct NoteRecord: Codable, FetchableRecord, PersistableRecord, Sendable, Equatable {
    static let databaseTableName = "note"

    var id: String
    var songId: String
    var bodyText: String
    var voiceTakeId: String?
    var mediaUri: String?
    var sectionRefId: String?
    var takeRefId: String?
    var createdAt: Int64
    var updatedAt: Int64
    var deleted: Int
    var deletedAt: Int64?
    var syncState: String
    var revision: Int64

    enum CodingKeys: String, CodingKey {
        case id
        case songId = "song_id"
        case bodyText = "body_text"
        case voiceTakeId = "voice_take_id"
        case mediaUri = "media_uri"
        case sectionRefId = "section_ref_id"
        case takeRefId = "take_ref_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deleted
        case deletedAt = "deleted_at"
        case syncState = "sync_state"
        case revision
    }

    var sync: SyncFields {
        get {
            SyncFields(
                createdAt: createdAt,
                updatedAt: updatedAt,
                deleted: deleted,
                deletedAt: deletedAt,
                syncState: syncState,
                revision: revision
            )
        }
        set {
            createdAt = newValue.createdAt
            updatedAt = newValue.updatedAt
            deleted = newValue.deleted
            deletedAt = newValue.deletedAt
            syncState = newValue.syncState
            revision = newValue.revision
        }
    }

    init(
        id: String,
        songId: String,
        bodyText: String,
        voiceTakeId: String?,
        mediaUri: String?,
        sectionRefId: String?,
        takeRefId: String?,
        sync: SyncFields
    ) {
        self.id = id
        self.songId = songId
        self.bodyText = bodyText
        self.voiceTakeId = voiceTakeId
        self.mediaUri = mediaUri
        self.sectionRefId = sectionRefId
        self.takeRefId = takeRefId
        self.createdAt = sync.createdAt
        self.updatedAt = sync.updatedAt
        self.deleted = sync.deleted
        self.deletedAt = sync.deletedAt
        self.syncState = sync.syncState
        self.revision = sync.revision
    }

    func toDomain() -> Note {
        Note(
            id: id,
            songId: songId,
            bodyText: bodyText,
            voiceTakeId: voiceTakeId,
            mediaUri: mediaUri,
            sectionRefId: sectionRefId,
            takeRefId: takeRefId,
            meta: sync.toMeta()
        )
    }
}

struct NudgeRecord: Codable, FetchableRecord, PersistableRecord, Sendable, Equatable {
    static let databaseTableName = "nudge"

    var id: String
    var targetSongId: String?
    var targetTakeId: String?
    var kind: String
    var title: String
    var body: String
    var isRead: Int
    var createdAt: Int64
    var updatedAt: Int64
    var deleted: Int
    var deletedAt: Int64?
    var syncState: String
    var revision: Int64

    enum CodingKeys: String, CodingKey {
        case id
        case targetSongId = "target_song_id"
        case targetTakeId = "target_take_id"
        case kind
        case title
        case body
        case isRead = "is_read"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deleted
        case deletedAt = "deleted_at"
        case syncState = "sync_state"
        case revision
    }

    var sync: SyncFields {
        get {
            SyncFields(
                createdAt: createdAt,
                updatedAt: updatedAt,
                deleted: deleted,
                deletedAt: deletedAt,
                syncState: syncState,
                revision: revision
            )
        }
        set {
            createdAt = newValue.createdAt
            updatedAt = newValue.updatedAt
            deleted = newValue.deleted
            deletedAt = newValue.deletedAt
            syncState = newValue.syncState
            revision = newValue.revision
        }
    }

    init(
        id: String,
        targetSongId: String?,
        targetTakeId: String?,
        kind: String,
        title: String,
        body: String,
        isRead: Int = 0,
        sync: SyncFields
    ) {
        self.id = id
        self.targetSongId = targetSongId
        self.targetTakeId = targetTakeId
        self.kind = kind
        self.title = title
        self.body = body
        self.isRead = isRead
        self.createdAt = sync.createdAt
        self.updatedAt = sync.updatedAt
        self.deleted = sync.deleted
        self.deletedAt = sync.deletedAt
        self.syncState = sync.syncState
        self.revision = sync.revision
    }

    func toDomain() -> Nudge {
        Nudge(
            id: id,
            targetSongId: targetSongId,
            targetTakeId: targetTakeId,
            kind: NudgeKind(rawValue: kind) ?? .userReminder,
            title: title,
            body: body,
            isRead: isRead == 1,
            meta: sync.toMeta()
        )
    }
}

struct SearchRow: Codable, FetchableRecord, Sendable, Equatable {
    let entityId: String
    let songId: String?
    let entityType: String
    let searchTitle: String
    let snippetText: String
    let rank: Double

    enum CodingKeys: String, CodingKey {
        case entityId = "entity_id"
        case songId = "song_id"
        case entityType = "entity_type"
        case searchTitle = "search_title"
        case snippetText = "snippet_text"
        case rank
    }
}

struct SongCountRow: Codable, FetchableRecord, Sendable, Equatable {
    let songId: String
    let cnt: Int
}
