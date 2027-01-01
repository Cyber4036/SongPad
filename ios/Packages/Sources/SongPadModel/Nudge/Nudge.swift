import Foundation

public enum NudgeKind: String, Sendable, Codable, CaseIterable, Hashable {
    case emptySection = "EMPTY_SECTION"
    case unassignedTake = "UNASSIGNED_TAKE"
    case staleInvestedSong = "STALE_INVESTED_SONG"
    case userReminder = "USER_REMINDER"
}

public struct Nudge: Sendable, Equatable, Hashable, Identifiable, Codable {
    public let id: String
    public var targetSongId: String?
    public var targetTakeId: String?
    public var kind: NudgeKind
    public var title: String
    public var body: String
    public var isRead: Bool
    public var meta: SyncMeta

    public init(
        id: String,
        targetSongId: String?,
        targetTakeId: String?,
        kind: NudgeKind,
        title: String,
        body: String,
        isRead: Bool,
        meta: SyncMeta
    ) {
        self.id = id
        self.targetSongId = targetSongId
        self.targetTakeId = targetTakeId
        self.kind = kind
        self.title = title
        self.body = body
        self.isRead = isRead
        self.meta = meta
    }
}

public struct NudgeCandidate: Sendable, Equatable, Hashable {
    public let kind: NudgeKind
    public let targetSongId: String?
    public let targetTakeId: String?
    public let songName: String?

    public init(kind: NudgeKind, targetSongId: String?, targetTakeId: String?, songName: String?) {
        self.kind = kind
        self.targetSongId = targetSongId
        self.targetTakeId = targetTakeId
        self.songName = songName
    }
}

public struct NudgeSnapshot: Sendable, Equatable, Hashable {
    public struct SongRef: Sendable, Equatable, Hashable {
        public let id: String
        public let name: String

        public init(id: String, name: String) {
            self.id = id
            self.name = name
        }
    }

    public struct TakeRef: Sendable, Equatable, Hashable {
        public let id: String
        public let createdAt: Int64

        public init(id: String, createdAt: Int64) {
            self.id = id
            self.createdAt = createdAt
        }
    }

    public struct InvestedSong: Sendable, Equatable, Hashable {
        public let id: String
        public let name: String
        public let updatedAt: Int64
        public let hasLyrics: Bool
        public let hasTakes: Bool

        public init(id: String, name: String, updatedAt: Int64, hasLyrics: Bool, hasTakes: Bool) {
            self.id = id
            self.name = name
            self.updatedAt = updatedAt
            self.hasLyrics = hasLyrics
            self.hasTakes = hasTakes
        }
    }

    public let nowMillis: Int64
    public let ongoingSongsWithEmptySection: [SongRef]
    public let unassignedTakes: [TakeRef]
    public let investedSongs: [InvestedSong]
    public let recentlyNudgedSongIds: Set<String>
    public let lastNudgeAtMillis: Int64?

    public init(
        nowMillis: Int64,
        ongoingSongsWithEmptySection: [SongRef],
        unassignedTakes: [TakeRef],
        investedSongs: [InvestedSong],
        recentlyNudgedSongIds: Set<String>,
        lastNudgeAtMillis: Int64?
    ) {
        self.nowMillis = nowMillis
        self.ongoingSongsWithEmptySection = ongoingSongsWithEmptySection
        self.unassignedTakes = unassignedTakes
        self.investedSongs = investedSongs
        self.recentlyNudgedSongIds = recentlyNudgedSongIds
        self.lastNudgeAtMillis = lastNudgeAtMillis
    }
}
