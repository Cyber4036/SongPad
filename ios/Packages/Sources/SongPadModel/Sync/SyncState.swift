import Foundation

/// In V1 every row is `LOCAL_ONLY`; the other values exist so the schema never needs a migration to grow sync.
public enum SyncState: String, Sendable, Codable, CaseIterable, Hashable {
    case localOnly = "LOCAL_ONLY"
    case pendingUpload = "PENDING_UPLOAD"
    case synced = "SYNCED"
    case pendingDelete = "PENDING_DELETE"
}

/// The six-column sync block carried by every user-data row. Written in V1, read by nothing.
public struct SyncMeta: Sendable, Equatable, Hashable, Codable {
    public var createdAt: Int64
    public var updatedAt: Int64
    public var deleted: Bool
    public var deletedAt: Int64?
    public var syncState: SyncState
    public var revision: Int64

    public init(
        createdAt: Int64,
        updatedAt: Int64,
        deleted: Bool = false,
        deletedAt: Int64? = nil,
        syncState: SyncState = .localOnly,
        revision: Int64 = 1
    ) {
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deleted = deleted
        self.deletedAt = deletedAt
        self.syncState = syncState
        self.revision = revision
    }

    public func touched(now: Int64) -> SyncMeta {
        var copy = self
        copy.updatedAt = now
        copy.revision += 1
        return copy
    }

    public func softDeleted(now: Int64) -> SyncMeta {
        var copy = self
        copy.updatedAt = now
        copy.deleted = true
        copy.deletedAt = now
        copy.revision += 1
        return copy
    }

    public static func create(now: Int64) -> SyncMeta {
        SyncMeta(createdAt: now, updatedAt: now)
    }
}
