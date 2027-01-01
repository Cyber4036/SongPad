import XCTest
@testable import SongPadModel

final class ClockMappingTests: XCTestCase {
    private func simulate(driftPpm: Double, jitterNanos: Int64 = 0, anchorEverySec: Int = 1) -> Int64 {
        let trueFramesPerNano = Double(AudioFormat.sampleRate) * (1.0 + driftPpm * 1e-6) / 1e9
        let mapping = ClockMapping()
        var worstErrorFrames: Int64 = 0
        var seed: UInt64 = 3
        let startNanos: Int64 = 10_000_000_000
        let totalSeconds = 300

        for sec in 0...totalSeconds {
            let t = startNanos + Int64(sec) * 1_000_000_000
            if sec % anchorEverySec == 0 {
                // Deterministic pseudo-Gaussian jitter in [-1, 1] * jitterNanos
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let unit = (Double(seed >> 33) / Double(1 << 31)) * 2.0 - 1.0
                let jitter = jitterNanos > 0 ? Int64(unit * Double(jitterNanos)) : 0
                let trueFrame = Int64(Double(t - startNanos) * trueFramesPerNano)
                mapping.addAnchor(framePosition: trueFrame, presentationTimeNanos: t + jitter)
            }
            let eventT = t + 400_000_000
            let trueFrameAtEvent = Int64(Double(eventT - startNanos) * trueFramesPerNano)
            let mapped = mapping.frameIndexFor(eventTimeNanos: eventT)
            worstErrorFrames = max(worstErrorFrames, abs(mapped - trueFrameAtEvent))
        }
        return worstErrorFrames
    }

    func testWith40PpmDriftAndNoJitterErrorStaysUnder2MsOver5Minutes() {
        let worst = simulate(driftPpm: 40.0)
        XCTAssertLessThan(AudioFormat.framesToMs(worst), 2)
    }

    func testWith80PpmDriftAnd50UsJitterErrorStaysUnder10Ms() {
        let worst = simulate(driftPpm: 80.0, jitterNanos: 50_000)
        XCTAssertLessThan(AudioFormat.framesToMs(worst), 10)
    }

    func testRejectedT0AnchorApproachAccumulatesDrift() {
        let driftPpm = 40.0
        let trueFramesPerNano = Double(AudioFormat.sampleRate) * (1.0 + driftPpm * 1e-6) / 1e9
        let mapping = ClockMapping()
        mapping.addAnchor(framePosition: 0, presentationTimeNanos: 0)
        let fiveMinutes: Int64 = 300_000_000_000
        let trueFrame = Int64(Double(fiveMinutes) * trueFramesPerNano)
        let errorMs = AudioFormat.framesToMs(abs(mapping.frameIndexFor(eventTimeNanos: fiveMinutes) - trueFrame))
        XCTAssertGreaterThanOrEqual(errorMs, 11)
    }

    func testOutputLatencyIsSubtractedSoNoteLandsWhereHeard() {
        let mapping = ClockMapping(outputLatencyFrames: 1_440)
        mapping.addAnchor(framePosition: 0, presentationTimeNanos: 0)
        mapping.addAnchor(framePosition: 48_000, presentationTimeNanos: 1_000_000_000)
        XCTAssertEqual(mapping.frameIndexFor(eventTimeNanos: 2_000_000_000), 96_000 - 1_440)
    }

    func testNoAnchorMapsToZeroAndNeverNegative() {
        let mapping = ClockMapping()
        XCTAssertEqual(mapping.frameIndexFor(eventTimeNanos: 123_456_789), 0)
        mapping.addAnchor(framePosition: 100, presentationTimeNanos: 1_000_000_000)
        XCTAssertEqual(mapping.frameIndexFor(eventTimeNanos: 0), 0)
    }

    func testOneTickIsExactlyFiftyFrames() {
        XCTAssertEqual(MidiTiming.framesPerTick, 50)
        XCTAssertEqual(MidiTiming.frameToTick(24_000), 480)
        XCTAssertEqual(MidiTiming.microsPerQuarter, 500_000)
    }
}
