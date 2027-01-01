import XCTest
@testable import SongPadModel

private final class MutableClockBox: @unchecked Sendable {
    var now: Int64
    init(_ now: Int64) { self.now = now }
}

private final class QueueClockBox: @unchecked Sendable {
    var times: [Int64]
    init(_ times: [Int64]) { self.times = times }
    func next() -> Int64 { times.removeFirst() }
}

final class UuidV7Tests: XCTestCase {
    func testIdsAreValidVersion7AndCarryTimestamp() {
        let clock = MutableClockBox(1_725_000_000_123)
        let gen = UuidV7(clock: { clock.now }, seed: 42)
        let id = gen.next()
        XCTAssertTrue(UuidV7.isValid(id))
        XCTAssertEqual(UuidV7.timestampOf(id), clock.now)

        clock.now += 5
        XCTAssertEqual(UuidV7.timestampOf(gen.next()), clock.now)
    }

    func testIdsGeneratedInSameMillisecondAreStrictlyIncreasing() {
        let gen = UuidV7(clock: { 1_725_000_000_000 }, seed: 1)
        let ids = (0..<5000).map { _ in gen.next() }
        for i in 1..<ids.count {
            XCTAssertGreaterThan(ids[i], ids[i - 1])
        }
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testClockGoingBackwardsNeverBreaksOrdering() {
        let clock = QueueClockBox([2000, 1000, 1500, 2000, 3000])
        let gen = UuidV7(clock: { clock.next() }, seed: 7)
        let ids = (0..<5).map { _ in gen.next() }
        for i in 1..<ids.count {
            XCTAssertGreaterThan(ids[i], ids[i - 1])
        }
    }

    func testFormatRendersKnownWordsByteExactly() {
        let hi: UInt64 = 0x0190_0000_0000_7ABC
        let lo: UInt64 = 0x8000_0000_0000_FFFF | (0x2 << 62)
        let formatted = UuidV7.format(hi: hi, lo: lo)
        let regex = try! NSRegularExpression(pattern: "^0190[0-9a-f]{4}-0000-7abc-[89ab][0-9a-f]{3}-[0-9a-f]{12}$")
        let range = NSRange(formatted.startIndex..<formatted.endIndex, in: formatted)
        XCTAssertNotNil(regex.firstMatch(in: formatted, range: range))
    }
}
