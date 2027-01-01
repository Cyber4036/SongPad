import Foundation

/// `song.json` manifest embedded inside `.songpad` / `.zip` bundles (`schemaVersion = 1`).
public struct SongBundleManifest: Codable, Sendable, Equatable, Hashable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let generator: String
    public let exportedAtMillis: Int64
    public let mode: String
    public let song: SongInfo
    public let takes: [TakeInfo]
    public let sections: [SectionInfo]
    public let notes: [NoteInfo]

    public struct SongInfo: Codable, Sendable, Equatable, Hashable {
        public let id: String
        public let name: String
        public let status: String
        public let favorite: Bool
        public let createdAtMillis: Int64
        public let updatedAtMillis: Int64

        public init(
            id: String,
            name: String,
            status: String,
            favorite: Bool,
            createdAtMillis: Int64,
            updatedAtMillis: Int64
        ) {
            self.id = id
            self.name = name
            self.status = status
            self.favorite = favorite
            self.createdAtMillis = createdAtMillis
            self.updatedAtMillis = updatedAtMillis
        }
    }

    public struct TakeInfo: Codable, Sendable, Equatable, Hashable {
        public let id: String
        public let name: String
        public let type: String
        public let durationMs: Int64
        public let createdAtMillis: Int64
        public let audioFile: String?
        /// Source format the audio came from: `"flac"`, `"m4a"`, `"wav"`, `"mp3"`, or `"pcm"`.
        public let sourceFormat: String?
        public let exportFormat: String?
        public let midiFile: String?

        public init(
            id: String,
            name: String,
            type: String,
            durationMs: Int64,
            createdAtMillis: Int64,
            audioFile: String?,
            sourceFormat: String?,
            exportFormat: String?,
            midiFile: String?
        ) {
            self.id = id
            self.name = name
            self.type = type
            self.durationMs = durationMs
            self.createdAtMillis = createdAtMillis
            self.audioFile = audioFile
            self.sourceFormat = sourceFormat
            self.exportFormat = exportFormat
            self.midiFile = midiFile
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encode(name, forKey: .name)
            try container.encode(type, forKey: .type)
            try container.encode(durationMs, forKey: .durationMs)
            try container.encode(createdAtMillis, forKey: .createdAtMillis)
            try container.encode(audioFile, forKey: .audioFile)
            try container.encode(sourceFormat, forKey: .sourceFormat)
            try container.encode(exportFormat, forKey: .exportFormat)
            try container.encode(midiFile, forKey: .midiFile)
        }
    }

    public struct SectionInfo: Codable, Sendable, Equatable, Hashable {
        public let id: String
        public let label: String
        public let tag: String
        public let sortOrder: Int
        public let bodyText: String
        public let customLabel: String?

        public init(
            id: String,
            label: String,
            tag: String,
            sortOrder: Int,
            bodyText: String = "",
            customLabel: String? = nil
        ) {
            self.id = id
            self.label = label
            self.tag = tag
            self.sortOrder = sortOrder
            self.bodyText = bodyText
            self.customLabel = customLabel
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try container.decode(String.self, forKey: .id)
            self.label = try container.decode(String.self, forKey: .label)
            self.tag = try container.decode(String.self, forKey: .tag)
            self.sortOrder = try container.decode(Int.self, forKey: .sortOrder)
            self.bodyText = try container.decodeIfPresent(String.self, forKey: .bodyText) ?? ""
            self.customLabel = try container.decodeIfPresent(String.self, forKey: .customLabel)
        }
        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encode(label, forKey: .label)
            try container.encode(tag, forKey: .tag)
            try container.encode(sortOrder, forKey: .sortOrder)
            try container.encode(bodyText, forKey: .bodyText)
            try container.encode(customLabel, forKey: .customLabel)
        }
    }

    public struct NoteInfo: Codable, Sendable, Equatable, Hashable {
        public let id: String
        public let createdAtMillis: Int64
        public let sectionRefId: String?
        public let takeRefId: String?
        public let bodyText: String

        public init(
            id: String,
            createdAtMillis: Int64,
            sectionRefId: String?,
            takeRefId: String?,
            bodyText: String = ""
        ) {
            self.id = id
            self.createdAtMillis = createdAtMillis
            self.sectionRefId = sectionRefId
            self.takeRefId = takeRefId
            self.bodyText = bodyText
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try container.decode(String.self, forKey: .id)
            self.createdAtMillis = try container.decode(Int64.self, forKey: .createdAtMillis)
            self.sectionRefId = try container.decodeIfPresent(String.self, forKey: .sectionRefId)
            self.takeRefId = try container.decodeIfPresent(String.self, forKey: .takeRefId)
            self.bodyText = try container.decodeIfPresent(String.self, forKey: .bodyText) ?? ""
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encode(createdAtMillis, forKey: .createdAtMillis)
            try container.encode(sectionRefId, forKey: .sectionRefId)
            try container.encode(takeRefId, forKey: .takeRefId)
            try container.encode(bodyText, forKey: .bodyText)
        }
    }

    public init(
        schemaVersion: Int = SongBundleManifest.currentSchemaVersion,
        generator: String,
        exportedAtMillis: Int64,
        mode: String,
        song: SongInfo,
        takes: [TakeInfo],
        sections: [SectionInfo],
        notes: [NoteInfo]
    ) {
        self.schemaVersion = schemaVersion
        self.generator = generator
        self.exportedAtMillis = exportedAtMillis
        self.mode = mode
        self.song = song
        self.takes = takes
        self.sections = sections
        self.notes = notes
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        self.generator = try container.decode(String.self, forKey: .generator)
        self.exportedAtMillis = try container.decode(Int64.self, forKey: .exportedAtMillis)
        self.mode = try container.decode(String.self, forKey: .mode)
        self.song = try container.decode(SongInfo.self, forKey: .song)
        self.takes = try container.decodeIfPresent([TakeInfo].self, forKey: .takes) ?? []
        self.sections = try container.decodeIfPresent([SectionInfo].self, forKey: .sections) ?? []
        self.notes = try container.decodeIfPresent([NoteInfo].self, forKey: .notes) ?? []
    }

    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        JSONDecoder()
    }
}
