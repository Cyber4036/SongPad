import Foundation
import SongPadModel

public final class FakePlaybackController: PlaybackController, @unchecked Sendable {
    private let lock = NSLock()
    private let stateChannel = CurrentValueChannel<PlaybackState>(.idle)
    private var _durationMs: Int64
    private var _played: [PlaybackSource] = []

    public init(durationMs: Int64 = 15_000) {
        self._durationMs = durationMs
    }

    public var stateStream: AsyncStream<PlaybackState> { stateChannel.stream() }
    public var currentState: PlaybackState { stateChannel.value }

    public var durationMs: Int64 {
        get { lock.lock(); defer { lock.unlock() }; return _durationMs }
        set { lock.lock(); _durationMs = newValue; lock.unlock() }
    }

    public var played: [PlaybackSource] {
        lock.lock(); defer { lock.unlock() }; return _played
    }

    public func play(source: PlaybackSource) {
        lock.lock()
        _played.append(source)
        let dur = _durationMs
        lock.unlock()
        stateChannel.value = .playing(source: source, positionMs: 0, durationMs: dur)
    }

    public func pause() {
        if case .playing(let source, let positionMs, let durationMs) = stateChannel.value {
            stateChannel.value = .paused(source: source, positionMs: positionMs, durationMs: durationMs)
        }
    }

    public func seekTo(positionMs: Int64) {
        stateChannel.update { current in
            switch current {
            case .playing(let source, _, let durationMs):
                return .playing(source: source, positionMs: positionMs, durationMs: durationMs)
            case .paused(let source, _, let durationMs):
                return .paused(source: source, positionMs: positionMs, durationMs: durationMs)
            default:
                return current
            }
        }
    }

    public func stop() {
        stateChannel.value = .idle
    }

    public func finish() {
        if let source = stateChannel.value.sourceOrNull {
            stateChannel.value = .ended(source: source, durationMs: durationMs)
        }
    }
}
