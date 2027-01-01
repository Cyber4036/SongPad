import Foundation
import SongPadModel
import SongPadUI

public typealias PeaksLoader = @Sendable (_ relativePath: String) async -> [Float]
public typealias PianoTimelineLoader = @Sendable (_ takeId: String) async -> PianoNoteTimeline

public enum LibraryRecoveryState: Sendable, Equatable, Hashable {
    case none
    case prompt(orphans: [OrphanedTake])
    case restoring
    case restored(takeIds: [String])
    case discardConfirm(orphans: [OrphanedTake])
}

public protocol LibraryRecoveryCoordinating: Sendable {
    var stateStream: AsyncStream<LibraryRecoveryState> { get }
    var currentState: LibraryRecoveryState { get }
    func setState(_ state: LibraryRecoveryState)
    func clear()
}

public final class InMemoryRecoveryCoordinator: LibraryRecoveryCoordinating, @unchecked Sendable {
    private let channel: CurrentValueChannel<LibraryRecoveryState>

    public init(initial: LibraryRecoveryState = .none) {
        self.channel = CurrentValueChannel(initial)
    }

    public var stateStream: AsyncStream<LibraryRecoveryState> { channel.stream() }
    public var currentState: LibraryRecoveryState { channel.value }

    public func setState(_ state: LibraryRecoveryState) {
        channel.value = state
    }

    public func clear() {
        channel.value = .none
    }
}

public extension TakeType {
    var displayLabel: String {
        switch self {
        case .voice: return "Voice"
        case .piano: return "Piano"
        case .voicePiano: return "Voice + Piano"
        }
    }

    var shortBadge: String {
        switch self {
        case .voice: return "VOX"
        case .piano: return "PNO"
        case .voicePiano: return "V+P"
        }
    }

    var systemImageName: String {
        switch self {
        case .voice: return "mic.fill"
        case .piano: return "pianokeys"
        case .voicePiano: return "waveform"
        }
    }
}

public extension TakeStatus {
    var badgeLabel: String? {
        switch self {
        case .transcoding: return "Processing"
        case .failed: return "Failed"
        case .orphaned: return "Recovered"
        case .recording, .ready: return nil
        }
    }
}

public extension SongStatus {
    var chipLabel: String {
        switch self {
        case .ongoing: return "Ongoing"
        case .finished: return "Finished"
        case .archived: return "Archived"
        }
    }

    var chipTone: TagTone {
        switch self {
        case .ongoing: return .accent2
        case .finished: return .accent
        case .archived: return .neutral
        }
    }
}

public extension SongFilter {
    var displayLabel: String {
        switch self {
        case .all: return "All"
        case .favorites: return "Favorites"
        case .ongoing: return "Ongoing"
        case .finished: return "Finished"
        case .archived: return "Archived"
        }
    }
}

public extension QualityMode {
    var displayLabel: String {
        switch self {
        case .standard: return "Standard"
        case .lossless: return "Lossless"
        }
    }
}

public enum SongFormatters: Sendable {
    public static func relativeTimeLabel(
        for millis: Int64,
        nowMillis: Int64 = SystemClock.shared.nowMillis()
    ) -> String {
        let diffMs = max(0, nowMillis - millis)
        let mins = diffMs / 60_000
        let hours = mins / 60
        let days = hours / 24
        if mins < 1 {
            return "just now"
        } else if mins < 60 {
            return "\(mins)m ago"
        } else if hours < 24 {
            return "\(hours)h ago"
        } else if days == 1 {
            return "Yesterday"
        } else if days < 7 {
            return "\(days)d ago"
        } else {
            return Date(timeIntervalSince1970: Double(millis) / 1000.0)
                .formatted(date: .abbreviated, time: .omitted)
        }
    }
}

internal final class SongTaskBag: @unchecked Sendable {
    private let lock = NSLock()
    private var tasks: [String: Task<Void, Never>] = [:]

    func set(_ task: Task<Void, Never>, forKey key: String) {
        lock.lock()
        let previous = tasks[key]
        tasks[key] = task
        lock.unlock()
        previous?.cancel()
    }

    func cancel(forKey key: String) {
        lock.lock()
        let previous = tasks.removeValue(forKey: key)
        lock.unlock()
        previous?.cancel()
    }

    func cancelAll() {
        lock.lock()
        let all = Array(tasks.values)
        tasks.removeAll()
        lock.unlock()
        for task in all {
            task.cancel()
        }
    }
}
