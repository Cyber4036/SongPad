import Foundation

/// A committed take, or the in-flight `.pcm.tmp` during review-before-save.
public enum PlaybackSource: Sendable, Equatable, Hashable {
    case committedTake(takeId: String, relativePath: String, mimeType: String)
    case rawPcm(takeId: String, relativePath: String)
    case inFlightPcm(takeId: String, relativePath: String, byteLength: Int64)

    public var takeId: String {
        switch self {
        case .committedTake(let takeId, _, _): return takeId
        case .rawPcm(let takeId, _): return takeId
        case .inFlightPcm(let takeId, _, _): return takeId
        }
    }

    public var relativePath: String {
        switch self {
        case .committedTake(_, let relativePath, _): return relativePath
        case .rawPcm(_, let relativePath): return relativePath
        case .inFlightPcm(_, let relativePath, _): return relativePath
        }
    }
}

public enum PlaybackState: Sendable, Equatable, Hashable {
    case idle
    case loading(source: PlaybackSource)
    case playing(source: PlaybackSource, positionMs: Int64, durationMs: Int64)
    case paused(source: PlaybackSource, positionMs: Int64, durationMs: Int64)
    case ended(source: PlaybackSource, durationMs: Int64)
    case error(source: PlaybackSource?, error: PlaybackError)

    public var sourceOrNull: PlaybackSource? {
        switch self {
        case .idle: return nil
        case .loading(let source): return source
        case .playing(let source, _, _): return source
        case .paused(let source, _, _): return source
        case .ended(let source, _): return source
        case .error(let source, _): return source
        }
    }
}

/// Single app-wide playback controller contract.
public protocol PlaybackController: Sendable {
    var stateStream: AsyncStream<PlaybackState> { get }
    var currentState: PlaybackState { get }
    func play(source: PlaybackSource)
    func pause()
    func seekTo(positionMs: Int64)
    func stop()
}
