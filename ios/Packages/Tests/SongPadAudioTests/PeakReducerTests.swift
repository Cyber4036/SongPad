import Foundation
import SongPadAudio
import XCTest

final class PeakReducerTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SongPadPeakReducerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testPublishesTenValuesPerSecondAndRoundTripsSpksFile() throws {
        let publishedBox = LockedBox<[Float]>([])

        let reducer = PeakReducer { amp in
            publishedBox.withLock { $0.append(amp) }
        }

        let count = 48_000 * 2 // 2 seconds of 440 Hz sine @ amplitude 16,000
        let samples: [Int16] = (0..<count).map { i in
            let theta = 2.0 * Double.pi * 440.0 * Double(i) / 48_000.0
            return Int16(sin(theta) * 16_000.0)
        }

        reducer.consume(samples)

        let published = publishedBox.value
        XCTAssertEqual(published.count, 20)
        XCTAssertTrue(published.allSatisfy { $0 >= 0.0 && $0 <= 1.0 })
        // 1.8 * RMS of 16,000-amplitude sine = 1.8 * (16000 / sqrt(2)) / 32768 ≈ 0.6215
        XCTAssertEqual(published[0], 0.62, accuracy: 0.1)

        let peaksURL = tempDir.appendingPathComponent("peaks.wave")
        try reducer.writePeaksFile(to: peaksURL)

        let raw = try Data(contentsOf: peaksURL)
        XCTAssertEqual(String(bytes: raw.prefix(4), encoding: .ascii), "SPKS")
        let peaksPerSec = (UInt16(raw[4]) << 8) | UInt16(raw[5])
        XCTAssertEqual(peaksPerSec, 100)

        let roundTripped = PeakReducer.readPeaksFile(at: peaksURL)
        XCTAssertEqual(roundTripped.count, 200)
        XCTAssertEqual(roundTripped[0], 16_000.0 / 32_768.0, accuracy: 0.02)
    }
}
