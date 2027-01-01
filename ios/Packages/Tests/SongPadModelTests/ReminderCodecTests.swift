import XCTest
@testable import SongPadModel

final class ReminderCodecTests: XCTestCase {
    private let now: Int64 = 1_725_000_000_000
    private let hour: Int64 = 60 * 60 * 1000

    private func makeNudge(
        id: String,
        songId: String? = "s1",
        takeId: String? = nil,
        title: String = "Reminder",
        body: String,
        isRead: Bool = false,
        deleted: Bool = false,
        kind: NudgeKind = .userReminder
    ) -> Nudge {
        var meta = SyncMeta.create(now: now - hour)
        meta.deleted = deleted
        return Nudge(
            id: id,
            targetSongId: songId,
            targetTakeId: takeId,
            kind: kind,
            title: title,
            body: body,
            isRead: isRead,
            meta: meta
        )
    }

    func testEncodeAndDecodeRoundTripsPresetDueAtMillisAndMessage() {
        let dueAt = now + ReminderPreset.tomorrow.offsetMillis
        let encoded = ReminderCodec.encodeBody(dueAtMillis: dueAt, preset: .tomorrow, message: "Revisit the bridge.")
        let decoded = ReminderCodec.decodeBody(encoded)
        XCTAssertEqual(decoded.dueAtMillis, dueAt)
        XCTAssertEqual(decoded.preset, .tomorrow)
        XCTAssertEqual(decoded.message, "Revisit the bridge.")
    }

    func testDecodePlainLegacyNudgeBodyLeavesDueAtMillisNil() {
        let decoded = ReminderCodec.decodeBody("A gentle prompt.")
        XCTAssertNil(decoded.dueAtMillis)
        XCTAssertNil(decoded.preset)
        XCTAssertEqual(decoded.message, "A gentle prompt.")
    }

    func testSummarizeSeparatesDueAndScheduledAndTracksUnreadAndActiveMaps() {
        let dueSong = makeNudge(
            id: "r1",
            songId: "s1",
            body: ReminderCodec.encodeBody(dueAtMillis: now - 10_000, preset: .laterToday, message: "Due now"),
            isRead: false
        )
        let futureTake = makeNudge(
            id: "r2",
            songId: "s2",
            takeId: "t1",
            body: ReminderCodec.encodeBody(dueAtMillis: now + 24 * hour, preset: .tomorrow, message: "Tomorrow"),
            isRead: false
        )
        let readDue = makeNudge(
            id: "r3",
            songId: "s3",
            body: ReminderCodec.encodeBody(dueAtMillis: now - 5_000, preset: .in3Days, message: "Already read"),
            isRead: true
        )

        let summary = ReminderCodec.summarize(nudges: [dueSong, futureTake, readDue], nowMillis: now)
        XCTAssertEqual(summary.unreadDueCount, 1)
        XCTAssertTrue(summary.hasUnread)
        XCTAssertEqual(summary.dueReminders.map(\.id), ["r1", "r3"])
        XCTAssertEqual(summary.scheduledReminders.map(\.id), ["r2"])
        XCTAssertTrue(summary.hasActiveReminderForSong("s1"))
        XCTAssertTrue(summary.hasActiveReminderForSong("s2"))
        XCTAssertFalse(summary.hasActiveReminderForSong("s3"))
        XCTAssertTrue(summary.hasActiveReminderForTake("t1"))
        XCTAssertEqual(summary.activeForTake("t1")?.preset, .tomorrow)
    }

    func testPresetsCoverLaterTodayTomorrowAndIn3Days() {
        XCTAssertEqual(ReminderPreset.allCases.map(\.label), ["Later today", "Tomorrow", "In 3 days"])
    }
}
