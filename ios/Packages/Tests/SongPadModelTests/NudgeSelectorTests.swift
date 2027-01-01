import XCTest
@testable import SongPadModel

final class NudgeSelectorTests: XCTestCase {
    private let now: Int64 = 1_725_000_000_000
    private let hour: Int64 = 60 * 60 * 1000
    private let selector = NudgeSelector()

    private func snapshot(
        empty: [NudgeSnapshot.SongRef] = [],
        unassigned: [NudgeSnapshot.TakeRef] = [],
        invested: [NudgeSnapshot.InvestedSong] = [],
        recent: Set<String> = []
    ) -> NudgeSnapshot {
        NudgeSnapshot(
            nowMillis: now,
            ongoingSongsWithEmptySection: empty,
            unassignedTakes: unassigned,
            investedSongs: invested,
            recentlyNudgedSongIds: recent,
            lastNudgeAtMillis: nil
        )
    }

    func testNothingEligibleYieldsNoNudge() {
        XCTAssertNil(selector.select(snapshot: snapshot()))
    }

    func testEmptySectionOnOngoingSongWinsOverEverything() {
        let s = snapshot(
            empty: [NudgeSnapshot.SongRef(id: "s1", name: "Midnight Riff")],
            unassigned: [NudgeSnapshot.TakeRef(id: "t1", createdAt: now - 72 * hour)]
        )
        let selected = selector.select(snapshot: s)
        XCTAssertEqual(selected?.kind, .emptySection)
        XCTAssertEqual(selected?.targetSongId, "s1")
    }

    func testUnassignedTakeMustBeOlderThan48Hours() {
        XCTAssertNil(selector.select(snapshot: snapshot(unassigned: [NudgeSnapshot.TakeRef(id: "t1", createdAt: now - 47 * hour)])))
        let c = selector.select(snapshot: snapshot(unassigned: [NudgeSnapshot.TakeRef(id: "t1", createdAt: now - 49 * hour)]))
        XCTAssertEqual(c?.kind, .unassignedTake)
        XCTAssertEqual(c?.targetTakeId, "t1")
    }

    func testStaleInvestedSongRequiresBothLyricsAndTakesAndSevenDays() {
        let eightDays = now - 8 * 24 * hour
        let onlyLyrics = NudgeSnapshot.InvestedSong(id: "a", name: "A", updatedAt: eightDays, hasLyrics: true, hasTakes: false)
        let both = NudgeSnapshot.InvestedSong(id: "b", name: "B", updatedAt: eightDays, hasLyrics: true, hasTakes: true)
        let fresh = NudgeSnapshot.InvestedSong(id: "c", name: "C", updatedAt: now - 2 * 24 * hour, hasLyrics: true, hasTakes: true)
        XCTAssertNil(selector.select(snapshot: snapshot(invested: [onlyLyrics, fresh])))
        XCTAssertEqual(selector.select(snapshot: snapshot(invested: [onlyLyrics, both, fresh]))?.targetSongId, "b")
    }

    func testRecentlyNudgedSongsAreSkipped() {
        let s = snapshot(
            empty: [NudgeSnapshot.SongRef(id: "s1", name: "A"), NudgeSnapshot.SongRef(id: "s2", name: "B")],
            recent: ["s1"]
        )
        XCTAssertEqual(selector.select(snapshot: s)?.targetSongId, "s2")
    }

    func testCadenceGateHonoursIntervalPlusJitter() {
        XCTAssertTrue(selector.isCadenceSatisfied(nowMillis: now, lastNudgeAtMillis: nil, jitterMillis: 0))
        XCTAssertFalse(selector.isCadenceSatisfied(nowMillis: now, lastNudgeAtMillis: now - 23 * hour, jitterMillis: 0))
        XCTAssertTrue(selector.isCadenceSatisfied(nowMillis: now, lastNudgeAtMillis: now - 25 * hour, jitterMillis: 0))
        XCTAssertFalse(selector.isCadenceSatisfied(nowMillis: now, lastNudgeAtMillis: now - 25 * hour, jitterMillis: 2 * hour))
    }
}
