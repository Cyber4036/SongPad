import Foundation
import SongPadModel

public final class FakeAudioRecorderEngine: AudioRecorderEngine, @unchecked Sendable {
    private let lock = NSLock()
    private let amplitudesChannel = PassthroughChannel<Float>(bufferingPolicy: .bufferingNewest(64))
    private let stateChannel = CurrentValueChannel<RecordingState>(.idle)
    private let framesChannel = CurrentValueChannel<Int64>(0)

    private var _failStartWith: (any DomainError)?
    private var _failResumeWith: (any DomainError)?
    private var _config: CaptureConfig?
    private var _calls: [String] = []
    private var _framesPerNano: Double = Double(AudioFormat.sampleRate) / 1e9
    private var _anchorNanos: Int64 = 0

    public init() {}

    public var amplitudesStream: AsyncStream<Float> { amplitudesChannel.stream() }
    public var stateStream: AsyncStream<RecordingState> { stateChannel.stream() }
    public var currentState: RecordingState { stateChannel.value }
    public var framesWrittenStream: AsyncStream<Int64> { framesChannel.stream() }
    public var currentFramesWritten: Int64 { framesChannel.value }

    public var failStartWith: (any DomainError)? {
        get { lock.lock(); defer { lock.unlock() }; return _failStartWith }
        set { lock.lock(); _failStartWith = newValue; lock.unlock() }
    }

    public var failResumeWith: (any DomainError)? {
        get { lock.lock(); defer { lock.unlock() }; return _failResumeWith }
        set { lock.lock(); _failResumeWith = newValue; lock.unlock() }
    }

    public var config: CaptureConfig? {
        get { lock.lock(); defer { lock.unlock() }; return _config }
        set { lock.lock(); _config = newValue; lock.unlock() }
    }

    public var calls: [String] {
        lock.lock(); defer { lock.unlock() }; return _calls
    }

    public var framesPerNano: Double {
        get { lock.lock(); defer { lock.unlock() }; return _framesPerNano }
        set { lock.lock(); _framesPerNano = newValue; lock.unlock() }
    }

    public var anchorNanos: Int64 {
        get { lock.lock(); defer { lock.unlock() }; return _anchorNanos }
        set { lock.lock(); _anchorNanos = newValue; lock.unlock() }
    }

    public func start(config: CaptureConfig) async -> Result<Void, DomainException> {
        lock.lock()
        _calls.append("start")
        let failErr = _failStartWith
        lock.unlock()

        if let failErr { return domainFailure(failErr) }
        guard case .idle = stateChannel.value else {
            return domainFailure(CaptureError.alreadyRecording)
        }
        lock.lock()
        _config = config
        lock.unlock()
        framesChannel.value = 0
        stateChannel.value = .recording(elapsedMs: 0)
        return .success(())
    }

    public func pause() async -> Result<Void, DomainException> {
        lock.lock()
        _calls.append("pause")
        lock.unlock()
        guard case .recording(let elapsedMs) = stateChannel.value else {
            return domainFailure(CaptureError.notRecording)
        }
        stateChannel.value = .paused(elapsedMs: elapsedMs)
        return .success(())
    }

    public func resume() async -> Result<Void, DomainException> {
        lock.lock()
        _calls.append("resume")
        let failErr = _failResumeWith
        lock.unlock()

        if let failErr { return domainFailure(failErr) }
        let elapsed: Int64
        switch stateChannel.value {
        case .paused(let elapsedMs):
            elapsed = elapsedMs
        case .interrupted:
            elapsed = AudioFormat.framesToMs(framesChannel.value)
        default:
            return domainFailure(CaptureError.notRecording)
        }
        stateChannel.value = .recording(elapsedMs: elapsed)
        return .success(())
    }

    public func stopAndCommit(takeId: String) async -> Result<CapturedAudio, DomainException> {
        lock.lock()
        _calls.append("stopAndCommit")
        lock.unlock()
        if case .idle = stateChannel.value {
            return domainFailure(CaptureError.notRecording)
        }
        let frames = framesChannel.value
        stateChannel.value = .idle
        return .success(
            CapturedAudio(
                takeId: takeId,
                relativePath: TakePaths.pcm(takeId),
                frames: frames,
                byteSize: AudioFormat.bytesForFrames(frames),
                peaksPath: TakePaths.peaks(takeId)
            )
        )
    }

    public func discard() async -> Result<Void, DomainException> {
        lock.lock()
        _calls.append("discard")
        lock.unlock()
        stateChannel.value = .idle
        framesChannel.value = 0
        return .success(())
    }

    public func frameIndexFor(eventTimeNanos: Int64) -> Int64 {
        lock.lock()
        let fpn = _framesPerNano
        let anchor = _anchorNanos
        lock.unlock()
        return max(0, Int64((Double(eventTimeNanos - anchor) * fpn).rounded()))
    }

    // MARK: - Test controls

    public func emitAmplitude(_ value: Float) {
        amplitudesChannel.send(value)
    }

    public func simulateFrames(_ frames: Int64) {
        let total = framesChannel.update { $0 + frames }
        if case .recording = stateChannel.value {
            stateChannel.value = .recording(elapsedMs: AudioFormat.framesToMs(total))
        }
    }

    public func interrupt(reason: InterruptionReason) {
        stateChannel.value = .interrupted(reason: reason)
    }

    public func fail(error: CaptureError) {
        stateChannel.value = .failed(error: error)
    }
}
