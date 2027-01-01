import Foundation
import SongPadAudio
import SongPadModel
import XCTest

final class PcmWriterTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SongPadPcmWriterTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func makeSamples(count: Int, seed: Int = 1) -> [Int16] {
        (0..<count).map { i in
            Int16(truncatingIfNeeded: (i * seed) % 32_767)
        }
    }

    func testFsyncCadenceIsRoughlyOneSecondOfAudio() throws {
        let pcmURL = tempDir.appendingPathComponent("audio.pcm.tmp")
        let writer = PcmWriter(fileURL: pcmURL, syncEverySamples: 48_000)
        try writer.open(append: false)

        let chunk = makeSamples(count: 960)
        var syncs = 0
        for _ in 0..<150 { // 150 * 20 ms = 3.0 s
            if try writer.write(chunk) {
                syncs += 1
            }
        }

        XCTAssertEqual(syncs, 3)
        XCTAssertEqual(writer.samplesSynced, 144_000)

        try writer.close()
        let attrs = try FileManager.default.attributesOfItem(atPath: pcmURL.path)
        let size = (attrs[.size] as? NSNumber)?.int64Value
        XCTAssertEqual(size, 150 * 960 * 2)
        XCTAssertEqual(writer.syncCount, 4)
    }

    func testBytesAreLittleEndianAndTruncatedFileIsWholeSamples() throws {
        let pcmURL = tempDir.appendingPathComponent("audio.pcm.tmp")
        let writer = PcmWriter(fileURL: pcmURL)
        try writer.open(append: false)

        var samples = makeSamples(count: 4, seed: 1000)
        samples[0] = 0x1234
        try writer.write(samples)
        try writer.close()

        let data = try Data(contentsOf: pcmURL)
        XCTAssertEqual(data.count, 8)
        XCTAssertEqual(data[0], 0x34)
        XCTAssertEqual(data[1], 0x12)

        // Truncate mid-sample (5 bytes -> 2 whole frames)
        try data.prefix(5).write(to: pcmURL)
        let truncatedAttrs = try FileManager.default.attributesOfItem(atPath: pcmURL.path)
        let truncatedSize = (truncatedAttrs[.size] as? NSNumber)?.int64Value ?? 0
        XCTAssertEqual(AudioFormat.framesForBytes(truncatedSize), 2)
    }
}
