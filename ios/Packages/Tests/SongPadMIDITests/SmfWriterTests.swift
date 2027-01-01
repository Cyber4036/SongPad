import XCTest
@testable import SongPadMIDI
import SongPadModel

final class SmfWriterTests: XCTestCase {
    private func hex(_ data: Data) -> String {
        data.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    func testEmptyPerformanceIsValidFileWithTempoAndEndOfTrack() {
        let bytes = SmfWriter.write([])
        XCTAssertEqual(
            hex(bytes),
            "4D 54 68 64 00 00 00 06 00 00 00 01 01 E0 " +
                "4D 54 72 6B 00 00 00 0B " +
                "00 FF 51 03 07 A1 20 " +
                "00 FF 2F 00"
        )
    }

    func testNoteOnAndOffLandOnExactTicksDerivedFromFrames() {
        let events = [
            MidiEvent(frameIndex: 24_000, note: 60, velocity: 100, isNoteOn: true),
            MidiEvent(frameIndex: 36_000, note: 60, velocity: 0, isNoteOn: false),
        ]
        let bytes = SmfWriter.write(events)
        let track = bytes.subdata(in: 0x16..<bytes.count)
        XCTAssertEqual(hex(track), "00 FF 51 03 07 A1 20 83 60 90 3C 64 81 70 80 3C 00 00 FF 2F 00")

        let trackLen = (Int(bytes[0x12]) << 24)
            | (Int(bytes[0x13]) << 16)
            | (Int(bytes[0x14]) << 8)
            | Int(bytes[0x15])
        XCTAssertEqual(trackLen, track.count)
    }

    func testEventsAreSortedByFrameWithNoteOffsBeforeNoteOnsOnEqualFrames() {
        let events = [
            MidiEvent(frameIndex: 100, note: 64, velocity: 90, isNoteOn: true),
            MidiEvent(frameIndex: 50, note: 60, velocity: 90, isNoteOn: true),
            MidiEvent(frameIndex: 100, note: 60, velocity: 0, isNoteOn: false),
        ]
        let bytes = SmfWriter.write(events)
        let track = hex(bytes.subdata(in: (0x16 + 7)..<(bytes.count - 4)))
        XCTAssertEqual(track, "01 90 3C 5A 01 80 3C 00 00 90 40 5A")
    }

    func testFiveMinutePerformanceStaysWithinVlqRangeAndOneTickIs50Frames() {
        let fiveMinFrames: Int64 = 48_000 * 300
        let bytes = SmfWriter.write([
            MidiEvent(frameIndex: fiveMinFrames, note: 60, velocity: 1, isNoteOn: true),
            MidiEvent(frameIndex: fiveMinFrames + 50, note: 60, velocity: 0, isNoteOn: false),
        ])
        let (delta, _) = Vlq.decode(bytes, offset: 0x16 + 7)
        XCTAssertEqual(delta, fiveMinFrames / 50)
    }
}
