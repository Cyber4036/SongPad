import Foundation

public struct NudgeSelector: Sendable {
    private let unassignedTakeAgeMillis: Int64
    private let staleDays: Int
    private let minIntervalMillis: Int64

    public init(
        unassignedTakeAgeMillis: Int64 = 48 * 60 * 60 * 1000,
        staleDays: Int = 7,
        minIntervalMillis: Int64 = 24 * 60 * 60 * 1000
    ) {
        self.unassignedTakeAgeMillis = unassignedTakeAgeMillis
        self.staleDays = staleDays
        self.minIntervalMillis = minIntervalMillis
    }

    public func select(snapshot: NudgeSnapshot) -> NudgeCandidate? {
        if let song = snapshot.ongoingSongsWithEmptySection.first(where: { !snapshot.recentlyNudgedSongIds.contains($0.id) }) {
            return NudgeCandidate(kind: .emptySection, targetSongId: song.id, targetTakeId: nil, songName: song.name)
        }

        if let take = snapshot.unassignedTakes
            .filter({ snapshot.nowMillis - $0.createdAt >= unassignedTakeAgeMillis })
            .max(by: { $0.createdAt < $1.createdAt }) {
            return NudgeCandidate(kind: .unassignedTake, targetSongId: nil, targetTakeId: take.id, songName: nil)
        }

        let staleCutoff = snapshot.nowMillis - Int64(staleDays) * 24 * 60 * 60 * 1000
        if let stale = snapshot.investedSongs
            .filter({ $0.hasLyrics && $0.hasTakes && $0.updatedAt < staleCutoff && !snapshot.recentlyNudgedSongIds.contains($0.id) })
            .min(by: { $0.updatedAt < $1.updatedAt }) {
            return NudgeCandidate(kind: .staleInvestedSong, targetSongId: stale.id, targetTakeId: nil, songName: stale.name)
        }

        return nil
    }

    public func isCadenceSatisfied(nowMillis: Int64, lastNudgeAtMillis: Int64?, jitterMillis: Int64) -> Bool {
        guard let last = lastNudgeAtMillis else { return true }
        return nowMillis - last >= minIntervalMillis + jitterMillis
    }
}
