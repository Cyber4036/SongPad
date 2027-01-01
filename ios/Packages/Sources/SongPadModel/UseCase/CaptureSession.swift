import Foundation

public struct CaptureSession: Sendable, Equatable, Hashable {
    public let takeId: String
    public let type: TakeType
    public let songId: String?
    public let qualityMode: QualityMode
    public let startedAtMillis: Int64

    public init(
        takeId: String,
        type: TakeType,
        songId: String?,
        qualityMode: QualityMode,
        startedAtMillis: Int64
    ) {
        self.takeId = takeId
        self.type = type
        self.songId = songId
        self.qualityMode = qualityMode
        self.startedAtMillis = startedAtMillis
    }

    public var pcmTmpPath: String { TakePaths.pcmTmp(takeId) }
    public var pcmPath: String { TakePaths.pcm(takeId) }
    public var eventsLogPath: String { TakePaths.eventsLog(takeId) }
}
