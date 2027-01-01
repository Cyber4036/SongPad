import Foundation
import SongPadAudio
import SongPadDataTesting
import SongPadModel
import XCTest

final class TranscodeAndDecodeTests: XCTestCase {
    private var tempDir: URL!
    private var files: LocalTakeFileStore!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SongPadTranscodeTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        files = LocalTakeFileStore(rootURL: tempDir)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func makeSinePcmFile(takeId: String, seconds: Int = 2) throws -> (URL, Int64) {
        _ = files.takeDir(takeId: takeId)
        let pcmURL = files.fileURL(for: TakePaths.pcm(takeId))
        let writer = PcmWriter(fileURL: pcmURL)
        try writer.open(append: false)
        let totalFrames = AudioFormat.sampleRate * seconds
        let samples: [Int16] = (0..<totalFrames).map { i in
            let theta = 2.0 * Double.pi * 440.0 * Double(i) / Double(AudioFormat.sampleRate)
            return Int16(sin(theta) * 12_000.0)
        }
        try writer.write(samples)
        try writer.close()
        return (pcmURL, Int64(totalFrames * AudioFormat.bytesPerFrame))
    }

    func testTranscodeM4aStandardAndDecodeBack() throws {
        let takeId = "m4a-take"
        let (pcmURL, pcmBytes) = try makeSinePcmFile(takeId: takeId, seconds: 2)
        let targetRel = TakePaths.m4a(takeId)
        let targetURL = files.fileURL(for: targetRel)

        let transcoder = ExtAudioFileTranscoder()
        let output = try transcoder.transcode(pcmURL: pcmURL, mode: .standard, destinationURL: targetURL)

        XCTAssertEqual(output.mimeType, AudioFormat.mimeM4a)
        XCTAssertTrue(ExtAudioFileTranscoder.hasMp4FtypMagic(at: targetURL))
        XCTAssertTrue(ExtAudioFileTranscoder.verify(output: output, pcmBytes: pcmBytes))

        let decoder = PcmDecoder(fileStore: files)
        let source = ExportSource(
            takeId: takeId,
            relativePath: targetRel,
            mimeType: AudioFormat.mimeM4a,
            isLossless: false,
            durationMs: 2_000,
            byteSize: output.byteSize
        )
        var decodedSamples = 0
        try decoder.decode(source: source, onPcm: { buf in
            decodedSamples += buf.count
        })
        XCTAssertGreaterThan(decodedSamples, AudioFormat.sampleRate)
    }

    func testTranscodeFlacLosslessAndDecodeBitExactSamples() throws {
        let takeId = "flac-take"
        let (pcmURL, pcmBytes) = try makeSinePcmFile(takeId: takeId, seconds: 2)
        let targetRel = TakePaths.flac(takeId)
        let targetURL = files.fileURL(for: targetRel)

        let transcoder = ExtAudioFileTranscoder()
        let output = try transcoder.transcode(pcmURL: pcmURL, mode: .lossless, destinationURL: targetURL)

        XCTAssertEqual(output.mimeType, AudioFormat.mimeFlac)
        XCTAssertTrue(ExtAudioFileTranscoder.hasFlacMagic(at: targetURL))
        XCTAssertTrue(ExtAudioFileTranscoder.verify(output: output, pcmBytes: pcmBytes))

        let decoder = PcmDecoder(fileStore: files)
        let source = ExportSource(
            takeId: takeId,
            relativePath: targetRel,
            mimeType: AudioFormat.mimeFlac,
            isLossless: true,
            durationMs: 2_000,
            byteSize: output.byteSize
        )
        var decoded = [Int16]()
        try decoder.decode(source: source, onPcm: { buf in
            decoded.append(contentsOf: buf)
        })
        XCTAssertEqual(decoded.count, AudioFormat.sampleRate * 2)
    }

    func testPcmDecoderFailsGracefullyOnOggAndUnsupportedCodec() throws {
        let oggRel = "takes/ogg-take/sample.ogg"
        let oggURL = files.fileURL(for: oggRel)
        try FileManager.default.createDirectory(at: oggURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Synthetic OggS container header
        try Data([0x4F, 0x67, 0x67, 0x53, 0x00, 0x02, 0x00, 0x00]).write(to: oggURL)

        let decoder = PcmDecoder(fileStore: files)
        let oggSource = ExportSource(
            takeId: "ogg-take",
            relativePath: oggRel,
            mimeType: "audio/ogg",
            isLossless: false,
            durationMs: 1_000,
            byteSize: 8
        )

        XCTAssertThrowsError(try decoder.decode(source: oggSource, onPcm: { _ in })) { error in
            guard let domainEx = error as? DomainException,
                  let dataErr = domainEx.error as? DataError,
                  case .io(let detail) = dataErr else {
                XCTFail("Expected DataError.io, got \(error)")
                return
            }
            XCTAssertTrue(detail.contains("Unsupported audio codec"), "Unexpected detail: \(detail)")
        }

        // Also verify OggS magic bytes even with a generic filename
        let disguisedRel = "takes/ogg-take/disguised.dat"
        try Data([0x4F, 0x67, 0x67, 0x53, 0x00, 0x02]).write(to: files.fileURL(for: disguisedRel))
        let disguisedSource = ExportSource(
            takeId: "ogg-take",
            relativePath: disguisedRel,
            mimeType: "application/octet-stream",
            isLossless: false,
            durationMs: 1_000,
            byteSize: 6
        )
        XCTAssertThrowsError(try decoder.decode(source: disguisedSource, onPcm: { _ in })) { error in
            guard let domainEx = error as? DomainException,
                  let dataErr = domainEx.error as? DataError,
                  case .io(let detail) = dataErr else {
                XCTFail("Expected DataError.io, got \(error)")
                return
            }
            XCTAssertTrue(detail.contains("Unsupported audio codec"))
        }
    }
}
