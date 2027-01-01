import XCTest
@testable import SongPadMIDI

final class VlqTests: XCTestCase {
    private func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    func testWorkedExampleFromSpec() {
        XCTAssertEqual(hex(Vlq.encode(1060)), "88 24")
    }

    func testBoundaries() {
        XCTAssertEqual(hex(Vlq.encode(0)), "00")
        XCTAssertEqual(hex(Vlq.encode(127)), "7F")
        XCTAssertEqual(hex(Vlq.encode(128)), "81 00")
        XCTAssertEqual(hex(Vlq.encode(16_383)), "FF 7F")
        XCTAssertEqual(hex(Vlq.encode(16_384)), "81 80 00")
        XCTAssertEqual(hex(Vlq.encode(0x0FFF_FFFF)), "FF FF FF 7F")
    }

    func testRoundTrips() {
        let samples: [Int64] = [0, 1, 127, 128, 255, 1060, 16_383, 16_384, 2_097_151, 2_097_152, 0x0FFF_FFFF]
        for v in samples {
            let enc = Vlq.encode(v)
            let (dec, n) = Vlq.decode(enc, offset: 0)
            XCTAssertEqual(dec, v)
            XCTAssertEqual(n, enc.count)
        }
    }
}
