import Foundation

public enum ReminderPreset: String, Sendable, Codable, CaseIterable, Hashable {
    case laterToday = "LATER_TODAY"
    case tomorrow = "TOMORROW"
    case in3Days = "IN_3_DAYS"

    public var label: String {
        switch self {
        case .laterToday: return "Later today"
        case .tomorrow: return "Tomorrow"
        case .in3Days: return "In 3 days"
        }
    }

    public var offsetMillis: Int64 {
        switch self {
        case .laterToday: return 4 * 60 * 60 * 1000
        case .tomorrow: return 24 * 60 * 60 * 1000
        case .in3Days: return 3 * 24 * 60 * 60 * 1000
        }
    }
}

public struct ReminderItem: Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public let targetSongId: String?
    public let targetTakeId: String?
    public let title: String
    public let body: String
    public let dueAtMillis: Int64
    public let preset: ReminderPreset?
    public let isDue: Bool
    public let isRead: Bool
    public let meta: SyncMeta

    public init(
        id: String,
        targetSongId: String?,
        targetTakeId: String?,
        title: String,
        body: String,
        dueAtMillis: Int64,
        preset: ReminderPreset?,
        isDue: Bool,
        isRead: Bool,
        meta: SyncMeta
    ) {
        self.id = id
        self.targetSongId = targetSongId
        self.targetTakeId = targetTakeId
        self.title = title
        self.body = body
        self.dueAtMillis = dueAtMillis
        self.preset = preset
        self.isDue = isDue
        self.isRead = isRead
        self.meta = meta
    }
}

public struct ReminderSummary: Sendable, Equatable, Hashable {
    public let reminders: [ReminderItem]
    public let unreadDueCount: Int
    public let activeBySongId: [String: ReminderItem]
    public let activeByTakeId: [String: ReminderItem]

    public init(
        reminders: [ReminderItem] = [],
        unreadDueCount: Int = 0,
        activeBySongId: [String: ReminderItem] = [:],
        activeByTakeId: [String: ReminderItem] = [:]
    ) {
        self.reminders = reminders
        self.unreadDueCount = unreadDueCount
        self.activeBySongId = activeBySongId
        self.activeByTakeId = activeByTakeId
    }

    public var hasUnread: Bool { unreadDueCount > 0 }
    public var dueReminders: [ReminderItem] { reminders.filter(\.isDue) }
    public var scheduledReminders: [ReminderItem] { reminders.filter { !$0.isDue } }

    public func activeForSong(_ songId: String) -> ReminderItem? { activeBySongId[songId] }
    public func activeForTake(_ takeId: String) -> ReminderItem? { activeByTakeId[takeId] }
    public func hasActiveReminderForSong(_ songId: String) -> Bool { activeBySongId[songId] != nil }
    public func hasActiveReminderForTake(_ takeId: String) -> Bool { activeByTakeId[takeId] != nil }
}

public protocol ReminderScheduler: Sendable {
    func schedule(_ reminder: ReminderItem)
    func cancel(reminderId: String)
    func cancelForTarget(songId: String?, takeId: String?)
}

public enum ReminderCodec: Sendable {
    private static let prefix = "songpad_reminder_v1:"
    private static let sep: Character = "|"

    public struct DecodedBody: Sendable, Equatable {
        public let dueAtMillis: Int64?
        public let preset: ReminderPreset?
        public let message: String

        public init(dueAtMillis: Int64?, preset: ReminderPreset?, message: String) {
            self.dueAtMillis = dueAtMillis
            self.preset = preset
            self.message = message
        }
    }

    public static func encodeBody(dueAtMillis: Int64, preset: ReminderPreset?, message: String) -> String {
        "\(prefix)\(dueAtMillis)|\(preset?.rawValue ?? "")|\(message)"
    }

    public static func decodeBody(_ body: String) -> DecodedBody {
        guard body.hasPrefix(prefix) else {
            return DecodedBody(dueAtMillis: nil, preset: nil, message: body)
        }
        let rest = body.dropFirst(prefix.count)
        guard let first = rest.firstIndex(of: sep) else {
            return DecodedBody(dueAtMillis: nil, preset: nil, message: body)
        }
        let afterFirst = rest.index(after: first)
        guard let second = rest[afterFirst...].firstIndex(of: sep) else {
            return DecodedBody(dueAtMillis: nil, preset: nil, message: body)
        }
        guard let due = Int64(rest[..<first]) else {
            return DecodedBody(dueAtMillis: nil, preset: nil, message: body)
        }
        let presetName = String(rest[afterFirst..<second])
        let preset = presetName.isEmpty ? nil : ReminderPreset(rawValue: presetName)
        let message = String(rest[rest.index(after: second)...])
        return DecodedBody(dueAtMillis: due, preset: preset, message: message)
    }

    public static func toReminderItem(nudge: Nudge, nowMillis: Int64) -> ReminderItem {
        let decoded = decodeBody(nudge.body)
        let dueAt = decoded.dueAtMillis ?? nudge.meta.createdAt
        return ReminderItem(
            id: nudge.id,
            targetSongId: nudge.targetSongId,
            targetTakeId: nudge.targetTakeId,
            title: nudge.title,
            body: decoded.message,
            dueAtMillis: dueAt,
            preset: decoded.preset,
            isDue: dueAt <= nowMillis,
            isRead: nudge.isRead,
            meta: nudge.meta
        )
    }

    public static func summarize(nudges: [Nudge], nowMillis: Int64) -> ReminderSummary {
        let items = nudges
            .filter { !$0.meta.deleted }
            .filter { $0.kind == .userReminder || !$0.isRead }
            .map { toReminderItem(nudge: $0, nowMillis: nowMillis) }
            .sorted { lhs, rhs in
                if lhs.isDue != rhs.isDue {
                    return lhs.isDue && !rhs.isDue
                }
                return lhs.dueAtMillis < rhs.dueAtMillis
            }

        var activeBySong: [String: ReminderItem] = [:]
        var activeByTake: [String: ReminderItem] = [:]
        for item in items where !item.isRead {
            if let takeId = item.targetTakeId {
                if activeByTake[takeId] == nil {
                    activeByTake[takeId] = item
                }
                if let songId = item.targetSongId, activeBySong[songId] == nil {
                    activeBySong[songId] = item
                }
            } else if let songId = item.targetSongId, activeBySong[songId] == nil {
                activeBySong[songId] = item
            }
        }

        let unreadDue = items.filter { $0.isDue && !$0.isRead }.count
        return ReminderSummary(
            reminders: items,
            unreadDueCount: unreadDue,
            activeBySongId: activeBySong,
            activeByTakeId: activeByTake
        )
    }
}
