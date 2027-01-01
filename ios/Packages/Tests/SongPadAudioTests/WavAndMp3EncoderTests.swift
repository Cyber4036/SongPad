import CLame
import Foundation
import SongPadAudio
import SongPadDataTesting
import SongPadModel
import XCTest

final class WavAndMp3EncoderTests: XCTestCase {
    private var tempDir: URL!
    private var files: LocalTakeFileStore!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SongPadEncodersTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        files = LocalTakeFileStore(rootURL: tempDir)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func writeRawPcmTake(takeId: String, frameCount: Int = 48_000) throws -> ExportSource {
        _ = files.takeDir(takeId: takeId)
        let rel = TakePaths.pcm(takeId)
        let url = files.fileURL(for: rel)
        let writer = PcmWriter(fileURL: url)
        try writer.open(append: false)
        let samples: [Int16] = (0..<frameCount).map { i in
            let theta = 2.0 * Double.pi * 440.0 * Double(i) / Double(AudioFormat.sampleRate)
            return Int16(sin(theta) * 14_000.0)
        }
        try writer.write(samples)
        try writer.close()

        let byteSize = Int64(frameCount * AudioFormat.bytesPerFrame)
        return ExportSource(
            takeId: takeId,
            relativePath: rel,
            mimeType: AudioFormat.mimeRawPcm,
            isLossless: true,
            durationMs: AudioFormat.framesToMs(Int64(frameCount)),
            byteSize: byteSize
        )
    }

    func testWavHeader44BytesAndBitExactPcmRoundTrip() throws {
        let header = WavHeader.makeHeader(pcmBytes: 96_000)
        XCTAssertEqual(header.count, 44)
        XCTAssertEqual(String(bytes: header[0..<4], encoding: .ascii), "RIFF")
        XCTAssertEqual(readLE32(header, 4), UInt32(36 + 96_000))
        XCTAssertEqual(String(bytes: header[8..<12], encoding: .ascii), "WAVE")
        XCTAssertEqual(readLE16(header, 20), 1) // PCM
        XCTAssertEqual(readLE16(header, 22), 1) // mono
        XCTAssertEqual(readLE32(header, 24), 48_000)
        XCTAssertEqual(readLE32(header, 28), 96_000)
        XCTAssertEqual(readLE16(header, 34), 16)
        XCTAssertEqual(readLE32(header, 40), 96_000)

        let source = try writeRawPcmTake(takeId: "wav-take", frameCount: 24_000)
        let decoder = PcmDecoder(fileStore: files)
        let encoder = WavExportEncoder(decoder: decoder)
        let wavURL = tempDir.appendingPathComponent("out.wav")

        let lastProgressBox = LockedBox<Float>(0)
        try encoder.encode(source: source, to: wavURL) { progress in
            lastProgressBox.value = progress
        }

        XCTAssertEqual(lastProgressBox.value, 1.0, accuracy: 0.001)

        let rawBytes = try Data(contentsOf: files.fileURL(for: source.relativePath))
        let wavBytes = try Data(contentsOf: wavURL)
        XCTAssertEqual(wavBytes.count, 44 + rawBytes.count)
        XCTAssertEqual(readLE32(wavBytes, 40), UInt32(rawBytes.count))
        XCTAssertEqual(Data(wavBytes.dropFirst(44)), rawBytes)
    }

    func testMp3ExportEncoderMatchesCLameAvailabilityAndEncodesWhenAvailable() throws {
        let source = try writeRawPcmTake(takeId: "mp3-take", frameCount: 48_000)
        let decoder = PcmDecoder(fileStore: files)
        let encoder = Mp3ExportEncoder(decoder: decoder)
        let mp3URL = tempDir.appendingPathComponent("out.mp3")

        let expectedAvailable = songpad_lame_is_available() != 0
        XCTAssertEqual(encoder.isAvailable, expectedAvailable)

        if encoder.isAvailable {
            try encoder.encode(source: source, to: mp3URL) { _ in }
            let mp3Data = try Data(contentsOf: mp3URL)
            XCTAssertGreaterThan(mp3Data.count, 1000)
        } else {
            XCTAssertThrowsError(try encoder.encode(source: source, to: mp3URL) { _ in }) { error in
                guard let domainEx = error as? DomainException,
                      let exportErr = domainEx.error as? ExportError,
                      case .encoderUnavailable = exportErr else {
                    XCTFail("Expected ExportError.encoderUnavailable, got \(error)")
                    return
                }
            }
        }
    }

    private func readLE16(_ data: Data, _ offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private func readLE32(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}
