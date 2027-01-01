import Foundation

public enum SongStatus: String, Sendable, Codable, CaseIterable, Hashable {
    case ongoing = "ONGOING"
    case finished = "FINISHED"
    case archived = "ARCHIVED"
}

public struct Song: Sendable, Equatable, Hashable, Identifiable, Codable {
    public let id: String
    public var name: String
    public var status: SongStatus
    public var isFavorite: Bool
    public var meta: SyncMeta
    public var takeCount: Int
    public var sectionCount: Int

    public init(
        id: String,
        name: String,
        status: SongStatus,
        isFavorite: Bool,
        meta: SyncMeta,
        takeCount: Int = 0,
        sectionCount: Int = 0
    ) {
        self.id = id
        self.name = name
        self.status = status
        self.isFavorite = isFavorite
        self.meta = meta
        self.takeCount = takeCount
        self.sectionCount = sectionCount
    }

    public var createdAt: Int64 { meta.createdAt }
    public var updatedAt: Int64 { meta.updatedAt }
}

public enum SongFilter: String, Sendable, Codable, CaseIterable, Hashable {
    case all = "ALL"
    case favorites = "FAVORITES"
    case ongoing = "ONGOING"
    case finished = "FINISHED"
    case archived = "ARCHIVED"
}

public enum SongStatusTransitions: Sendable {
    public static func toggleFinished(_ current: SongStatus) -> SongStatus {
        current == .finished ? .ongoing : .finished
    }

    public static func toggleArchived(_ current: SongStatus) -> SongStatus {
        current == .archived ? .ongoing : .archived
    }

    public static func finishActionLabel(_ current: SongStatus) -> String {
        current == .finished ? "Mark ongoing" : "Mark finished"
    }

    public static func archiveActionLabel(_ current: SongStatus) -> String {
        current == .archived ? "Unarchive" : "Archive"
    }

    public static func matches(status: SongStatus, favorite: Bool, filter: SongFilter) -> Bool {
        switch filter {
        case .all: return status != .archived
        case .favorites: return favorite
        case .ongoing: return status == .ongoing
        case .finished: return status == .finished
        case .archived: return status == .archived
        }
    }
}
