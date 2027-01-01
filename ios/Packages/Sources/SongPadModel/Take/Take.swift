import Foundation

public enum TakeType: String, Sendable, Codable, CaseIterable, Hashable {
    case voice = "VOICE"
    case piano = "PIANO"
    case voicePiano = "VOICE_PIANO"
}

public enum TakeStatus: String, Sendable, Codable, CaseIterable, Hashable {
    case recording = "RECORDING"
    case transcoding = "TRANSCODING"
    case ready = "READY"
    case orphaned = "ORPHANED"
    case failed = "FAILED"
}

public struct Take: Sendable, Equatable, Hashable, Identifiable, Codable {
    public let id: String
    public var songId: String?
    public var name: String
    public var type: TakeType
    public var status: TakeStatus
    public var durationMs: Int64
    public var audio: AudioAsset?
    public var midi: MidiAsset?
    public var meta: SyncMeta

    public init(
        id: String,
        songId: String?,
        name: String,
        type: TakeType,
        status: TakeStatus,
        durationMs: Int64,
        audio: AudioAsset?,
        midi: MidiAsset?,
        meta: SyncMeta
    ) {
        self.id = id
        self.songId = songId
        self.name = name
        self.type = type
        self.status = status
        self.durationMs = durationMs
        self.audio = audio
        self.midi = midi
        self.meta = meta
    }

    public var isUnassigned: Bool { songId == nil }
    public var isPlayable: Bool {
        status == .ready || status == .transcoding || (status == .failed && audio != nil)
    }
}

public struct AudioAsset: Sendable, Equatable, Hashable, Identifiable, Codable {
    public let id: String
    public let takeId: String
    public var relativePath: String
    public var mimeType: String
    public var sampleRate: Int
    public var bitDepth: Int
    public var byteSize: Int64
    public var peaksPath: String?

    public init(
        id: String,
        takeId: String,
        relativePath: String,
        mimeType: String,
        sampleRate: Int,
        bitDepth: Int,
        byteSize: Int64,
        peaksPath: String?
    ) {
        self.id = id
        self.takeId = takeId
        self.relativePath = relativePath
        self.mimeType = mimeType
        self.sampleRate = sampleRate
        self.bitDepth = bitDepth
        self.byteSize = byteSize
        self.peaksPath = peaksPath
    }

    public var isLossless: Bool { mimeType == AudioFormat.mimeFlac }
    public var isRawPcm: Bool { mimeType == AudioFormat.mimeRawPcm }
}

public struct MidiAsset: Sendable, Equatable, Hashable, Identifiable, Codable {
    public let id: String
    public let takeId: String
    public var relativePath: String
    public var ppq: Int
    public var byteSize: Int64
    public var eventCount: Int

    public init(
        id: String,
        takeId: String,
        relativePath: String,
        ppq: Int,
        byteSize: Int64,
        eventCount: Int = 0
    ) {
        self.id = id
        self.takeId = takeId
        self.relativePath = relativePath
        self.ppq = ppq
        self.byteSize = byteSize
        self.eventCount = eventCount
    }
}
