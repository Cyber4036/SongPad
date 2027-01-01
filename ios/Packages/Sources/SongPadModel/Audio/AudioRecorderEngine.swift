import Foundation

public enum InterruptionReason: String, Sendable, Equatable, Hashable {
    case focusLossTransient = "FOCUS_LOSS_TRANSIENT"
    case focusLossPermanent = "FOCUS_LOSS_PERMANENT"
    case headphonesUnplugged = "HEADPHONES_UNPLUGGED"
    case bluetoothDisconnected = "BLUETOOTH_DISCONNECTED"
    case lowStorage = "LOW_STORAGE"
}

public enum RecordingState: Sendable, Equatable, Hashable {
    case idle
    case recording(elapsedMs: Int64)
    case paused(elapsedMs: Int64)
    case interrupted(reason: InterruptionReason)
    case failed(error: CaptureError)
}

public struct CaptureConfig: Sendable, Equatable, Hashable {
    public let takeId: String
    public let takeType: TakeType
    public let qualityMode: QualityMode
    public let songId: String?

    public init(takeId: String, takeType: TakeType, qualityMode: QualityMode, songId: String?) {
        self.takeId = takeId
        self.takeType = takeType
        self.qualityMode = qualityMode
        self.songId = songId
    }
}

/// Real-time audio capture engine contract.
public protocol AudioRecorderEngine: Sendable {
    /// 10 Hz, normalized 0...1, drops oldest on slow UI consumers.
    var amplitudesStream: AsyncStream<Float> { get }
    var stateStream: AsyncStream<RecordingState> { get }
    var currentState: RecordingState { get }
    /// Ground-truth timeline: how many frames exist on the ring/disk path.
    var framesWrittenStream: AsyncStream<Int64> { get }
    var currentFramesWritten: Int64 { get }

    func start(config: CaptureConfig) async -> Result<Void, DomainException>
    func pause() async -> Result<Void, DomainException>
    func resume() async -> Result<Void, DomainException>
    func stopAndCommit(takeId: String) async -> Result<CapturedAudio, DomainException>
    func discard() async -> Result<Void, DomainException>

    /// Maps a UI-thread event time onto the audio frame timeline.
    func frameIndexFor(eventTimeNanos: Int64) -> Int64
}
