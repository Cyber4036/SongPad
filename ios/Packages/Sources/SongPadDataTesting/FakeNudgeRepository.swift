import Foundation
import SongPadModel

public final class FakeNudgeRepository: NudgeRepository, @unchecked Sendable {
    public let store: InMemoryStore
    private let lock = NSLock()
    private var _snapshot: NudgeSnapshot
    private var _missingTargets = Set<String>()

    public init(store: InMemoryStore = InMemoryStore()) {
        self.store = store
        self._snapshot = NudgeSnapshot(
            nowMillis: store.clock.nowMillis(),
            ongoingSongsWithEmptySection: [],
            unassignedTakes: [],
            investedSongs: [],
            recentlyNudgedSongIds: [],
            lastNudgeAtMillis: nil
        )
    }

    public var snapshotValue: NudgeSnapshot {
        get { lock.lock(); defer { lock.unlock() }; return _snapshot }
        set { lock.lock(); _snapshot = newValue; lock.unlock() }
    }

    public var missingTargets: Set<String> {
        get { lock.lock(); defer { lock.unlock() }; return _missingTargets }
        set { lock.lock(); _missingTargets = newValue; lock.unlock() }
    }

    public func observeHistory() -> AsyncStream<[Nudge]> {
        mapChannel(store.nudges) { map in
            map.values.filter { !$0.meta.deleted }.sorted { $0.meta.createdAt > $1.meta.createdAt }
        }
    }

    public func record(candidate: NudgeCandidate, title: String, body: String) async -> Result<Nudge, DomainException> {
        let nudge = Nudge(
            id: store.ids.newId(),
            targetSongId: candidate.targetSongId,
            targetTakeId: candidate.targetTakeId,
            kind: candidate.kind,
            title: title,
            body: body,
            isRead: false,
            meta: .create(now: store.clock.nowMillis())
        )
        store.nudges.update { current in
            var copy = current
            copy[nudge.id] = nudge
            return copy
        }
        return .success(nudge)
    }

    public func markRead(nudgeId: String) async -> Result<Void, DomainException> {
        guard var nudge = store.nudges.value[nudgeId] else {
            return domainFailure(DataError.notFound(entity: "Nudge", id: nudgeId))
        }
        nudge.isRead = true
        store.nudges.update { current in
            var copy = current
            copy[nudgeId] = nudge
            return copy
        }
        return .success(())
    }

    public func snapshot() async -> NudgeSnapshot {
        snapshotValue
    }

    public func targetExists(songId: String?, takeId: String?) async -> Bool {
        let missing = missingTargets
        if let songId {
            return !missing.contains(songId) && store.songs.value[songId]?.meta.deleted == false
        }
        if let takeId {
            return !missing.contains(takeId) && store.takes.value[takeId]?.meta.deleted == false
        }
        return false
    }
}
