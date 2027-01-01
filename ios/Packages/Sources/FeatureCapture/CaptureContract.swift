import Foundation
import SongPadModel

public typealias InterruptionReason = SongPadModel.InterruptionReason
public typealias CaptureSession = SongPadModel.CaptureSession

/// Scrubbable in-flight review playback state while paused/reviewing on the Record screen.
public struct ReviewPlayback: Sendable, Equatable, Hashable {
    public let positionMs: Int64
    public let durationMs: Int64
    public let isPlaying: Bool

    public init(positionMs: Int64 = 0, durationMs: Int64 = 0, isPlaying: Bool = false) {
        self.positionMs = positionMs
        self.durationMs = durationMs
        self.isPlaying = isPlaying
    }

    public var progress: Float {
        if durationMs <= 0 { return 0 }
        return min(max(Float(positionMs) / Float(durationMs), 0), 1)
    }
}

/// All 11 sealed screen states for the Capture state machine:
/// `ready` · `recording` · `paused` · `reviewing` · `saving` · `saved` ·
/// `discarded` · `interrupted` · `failed` · `permissionDenied` · `lowStorage`.
public enum CaptureState: Sendable, Equatable {
    case ready(type: TakeType, songId: String?, permission: PermissionState, qualityMode: QualityMode)
    case recording(session: CaptureSession, elapsedMs: Int64)
    case paused(session: CaptureSession, elapsedMs: Int64, review: ReviewPlayback = ReviewPlayback(), confirmDiscard: Bool = false)
    case reviewing(session: CaptureSession, elapsedMs: Int64, review: ReviewPlayback, confirmDiscard: Bool = false)
    case saving(session: CaptureSession)
    case saved(take: Take)
    case discarded(type: TakeType, songId: String?)
    /// Never auto-resumed: the user explicitly chooses Resume, Save, or Discard.
    case interrupted(session: CaptureSession, reason: InterruptionReason, elapsedMs: Int64, confirmDiscard: Bool = false)
    case failed(error: any DomainError, type: TakeType, songId: String?)
    case permissionDenied(type: TakeType, songId: String?, permanent: Bool)
    case lowStorage(type: TakeType, songId: String?, freeBytes: Int64)

    public static func == (lhs: CaptureState, rhs: CaptureState) -> Bool {
        switch (lhs, rhs) {
        case (.ready(let lt, let ls, let lp, let lq), .ready(let rt, let rs, let rp, let rq)):
            return lt == rt && ls == rs && lp == rp && lq == rq
        case (.recording(let ls, let le), .recording(let rs, let re)):
            return ls == rs && le == re
        case (.paused(let ls, let le, let lr, let lc), .paused(let rs, let re, let rr, let rc)):
            return ls == rs && le == re && lr == rr && lc == rc
        case (.reviewing(let ls, let le, let lr, let lc), .reviewing(let rs, let re, let rr, let rc)):
            return ls == rs && le == re && lr == rr && lc == rc
        case (.saving(let ls), .saving(let rs)):
            return ls == rs
        case (.saved(let lt), .saved(let rt)):
            return lt == rt
        case (.discarded(let lt, let ls), .discarded(let rt, let rs)):
            return lt == rt && ls == rs
        case (.interrupted(let ls, let lr, let le, let lc), .interrupted(let rs, let rr, let re, let rc)):
            return ls == rs && lr == rr && le == re && lc == rc
        case (.failed(let le, let lt, let ls), .failed(let re, let rt, let rs)):
            return le.message == re.message && lt == rt && ls == rs && String(reflecting: Swift.type(of: le)) == String(reflecting: Swift.type(of: re))
        case (.permissionDenied(let lt, let ls, let lp), .permissionDenied(let rt, let rs, let rp)):
            return lt == rt && ls == rs && lp == rp
        case (.lowStorage(let lt, let ls, let lb), .lowStorage(let rt, let rs, let rb)):
            return lt == rt && ls == rs && lb == rb
        default:
            return false
        }
    }

    public var type: TakeType {
        switch self {
        case .ready(let type, _, _, _): return type
        case .recording(let session, _): return session.type
        case .paused(let session, _, _, _): return session.type
        case .reviewing(let session, _, _, _): return session.type
        case .saving(let session): return session.type
        case .saved(let take): return take.type
        case .discarded(let type, _): return type
        case .interrupted(let session, _, _, _): return session.type
        case .failed(_, let type, _): return type
        case .permissionDenied(let type, _, _): return type
        case .lowStorage(let type, _, _): return type
        }
    }

    public var songId: String? {
        switch self {
        case .ready(_, let songId, _, _): return songId
        case .recording(let session, _): return session.songId
        case .paused(let session, _, _, _): return session.songId
        case .reviewing(let session, _, _, _): return session.songId
        case .saving(let session): return session.songId
        case .saved(let take): return take.songId
        case .discarded(_, let songId): return songId
        case .interrupted(let session, _, _, _): return session.songId
        case .failed(_, _, let songId): return songId
        case .permissionDenied(_, let songId, _): return songId
        case .lowStorage(_, let songId, _): return songId
        }
    }

    public var session: CaptureSession? {
        switch self {
        case .recording(let session, _),
             .paused(let session, _, _, _),
             .reviewing(let session, _, _, _),
             .saving(let session),
             .interrupted(let session, _, _, _):
            return session
        default:
            return nil
        }
    }

    public var elapsedMs: Int64 {
        switch self {
        case .recording(_, let elapsedMs),
             .paused(_, let elapsedMs, _, _),
             .reviewing(_, let elapsedMs, _, _),
             .interrupted(_, _, let elapsedMs, _):
            return elapsedMs
        default:
            return 0
        }
    }

    public var confirmDiscard: Bool {
        switch self {
        case .paused(_, _, _, let confirm),
             .reviewing(_, _, _, let confirm),
             .interrupted(_, _, _, let confirm):
            return confirm
        default:
            return false
        }
    }

    public var isIdle: Bool {
        switch self {
        case .ready, .permissionDenied, .discarded:
            return true
        default:
            return false
        }
    }

    public var holdsOpenTake: Bool {
        switch self {
        case .recording, .paused, .reviewing, .interrupted, .saving:
            return true
        default:
            return false
        }
    }

    public var isPianoLayerActive: Bool {
        switch self {
        case .ready, .recording, .paused:
            return type != .voice
        default:
            return false
        }
    }

    public var isCapturingPiano: Bool {
        if case .recording = self {
            return type != .voice
        }
        return false
    }

    public var qualityModeOrDefault: QualityMode {
        if case .ready(_, _, _, let mode) = self {
            return mode
        }
        return .standard
    }

    func withConfirmDiscard(_ value: Bool) -> CaptureState {
        switch self {
        case .paused(let session, let elapsed, let review, _):
            return .paused(session: session, elapsedMs: elapsed, review: review, confirmDiscard: value)
        case .reviewing(let session, let elapsed, let review, _):
            return .reviewing(session: session, elapsedMs: elapsed, review: review, confirmDiscard: value)
        case .interrupted(let session, let reason, let elapsed, _):
            return .interrupted(session: session, reason: reason, elapsedMs: elapsed, confirmDiscard: value)
        default:
            return self
        }
    }

    /// Normalizes high-frequency 10 Hz fields (`elapsedMs` while recording and `review.positionMs`/`durationMs`
    /// while reviewing/scrubbing) so SwiftUI screens observing `CaptureStore.discreteState` do not
    /// re-evaluate their entire view tree at 10 Hz.
    var withoutLiveTicks: CaptureState {
        switch self {
        case .recording(let session, _):
            return .recording(session: session, elapsedMs: 0)
        case .paused(let session, let elapsed, let review, let confirm):
            return .paused(
                session: session,
                elapsedMs: elapsed,
                review: ReviewPlayback(positionMs: 0, durationMs: 0, isPlaying: review.isPlaying),
                confirmDiscard: confirm
            )
        case .reviewing(let session, let elapsed, let review, let confirm):
            return .reviewing(
                session: session,
                elapsedMs: elapsed,
                review: ReviewPlayback(positionMs: 0, durationMs: 0, isPlaying: review.isPlaying),
                confirmDiscard: confirm
            )
        default:
            return self
        }
    }
}

/// All intents processed serially by `CaptureStore`.
public enum CaptureIntent: Sendable, Equatable {
    case selectType(TakeType)
    case permissionResult(PermissionState)
    case start
    case pause
    case resume
    case playReview
    case pauseReview
    case scrub(Float)
    case save(takeName: String, newSongName: String?)
    case requestDiscard
    case confirmDiscard
    case cancelDiscard
    /// Leaves a terminal/error state (`saved`, `discarded`, `failed`, `lowStorage`) for `ready`.
    case reset
    case keyDown(note: Int, velocity: Int, eventTimeNanos: Int64)
    case keyUp(note: Int, eventTimeNanos: Int64)
    case engineChanged(RecordingState)
    case playbackChanged(PlaybackState)
}

/// One-shot side effects emitted by `CaptureStore`.
public enum CaptureEffect: Sendable, Equatable, Hashable {
    case navigateToSong(songId: String)
    case requestMicrophonePermission
    case openAppSettings
    case message(text: String)
    case finished
}
