import Foundation

public struct TakeDraft: Sendable, Equatable, Hashable {
    public let takeId: String
    public let name: String
    public let type: TakeType
    public let songId: String?
    public let newSongName: String?
    public let audio: CapturedAudio
    public let midi: MidiAsset?
    public let qualityMode: QualityMode

    public init(
        takeId: String,
        name: String,
        type: TakeType,
        songId: String?,
        newSongName: String?,
        audio: CapturedAudio,
        midi: MidiAsset?,
        qualityMode: QualityMode
    ) {
        precondition(songId == nil || newSongName == nil, "A draft targets an existing song or a new one, not both.")
        self.takeId = takeId
        self.name = name
        self.type = type
        self.songId = songId
        self.newSongName = newSongName
        self.audio = audio
        self.midi = midi
        self.qualityMode = qualityMode
    }
}

public struct CapturedAudio: Sendable, Equatable, Hashable {
    public let takeId: String
    public let relativePath: String
    public let frames: Int64
    public let byteSize: Int64
    public let peaksPath: String?

    public init(
        takeId: String,
        relativePath: String,
        frames: Int64,
        byteSize: Int64,
        peaksPath: String?
    ) {
        self.takeId = takeId
        self.relativePath = relativePath
        self.frames = frames
        self.byteSize = byteSize
        self.peaksPath = peaksPath
    }

    public var durationMs: Int64 { AudioFormat.framesToMs(frames) }
}

public struct OrphanedTake: Sendable, Equatable, Hashable, Identifiable {
    public let takeId: String
    public let relativePcmTmpPath: String
    public let byteSize: Int64
    public let hasDbRow: Bool
    public let hasEventsLog: Bool
    public let songId: String?

    public var id: String { takeId }

    public init(
        takeId: String,
        relativePcmTmpPath: String,
        byteSize: Int64,
        hasDbRow: Bool,
        hasEventsLog: Bool,
        songId: String?
    ) {
        self.takeId = takeId
        self.relativePcmTmpPath = relativePcmTmpPath
        self.byteSize = byteSize
        self.hasDbRow = hasDbRow
        self.hasEventsLog = hasEventsLog
        self.songId = songId
    }

    public var durationMs: Int64 { AudioFormat.durationMsForBytes(byteSize) }
    public var isNoise: Bool { durationMs < AudioFormat.minRecoverableMs }
}
