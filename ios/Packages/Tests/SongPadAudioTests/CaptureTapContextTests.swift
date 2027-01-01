@preconcurrency import AVFoundation
import CSongPadAudio
import Foundation
import SongPadModel
import XCTest
@testable import SongPadAudio

final class CaptureTapContextTests: XCTestCase {
    func testNonInterleavedMono48kHzFloat32DoesNotNeedConverter() throws {
        guard let ring = songpad_ring_create(4096) else {
            XCTFail("Failed to allocate ring buffer")
            return
        }
        defer { songpad_ring_destroy(ring) }

        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: Double(AudioFormat.sampleRate),
            channels: 1,
            interleaved: false
        ) else {
            XCTFail("Failed to build non-interleaved format")
            return
        }

        let ctx = try CaptureTapContext(ringBuffer: ring, inputFormat: format)
        XCTAssertFalse(ctx.usesConverter)
    }

    func testInterleaved48kHzFloat32UsesConverterAndWritesSamplesSafely() throws {
        songpad_sampler_tap_set_enabled(false, false)
        guard let ring = songpad_ring_create(4096) else {
            XCTFail("Failed to allocate ring buffer")
            return
        }
        defer { songpad_ring_destroy(ring) }

        guard let interleavedFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: Double(AudioFormat.sampleRate),
            channels: 2,
            interleaved: true
        ) else {
            XCTFail("Failed to build interleaved format")
            return
        }

        let ctx = try CaptureTapContext(ringBuffer: ring, inputFormat: interleavedFormat)
        XCTAssertTrue(ctx.usesConverter)

        let frameCount: AVAudioFrameCount = 256
        guard let buffer = AVAudioPCMBuffer(pcmFormat: interleavedFormat, frameCapacity: frameCount) else {
            XCTFail("Failed to allocate interleaved PCM buffer")
            return
        }
        buffer.frameLength = frameCount

        let abl = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        guard let mData = abl.first?.mData else {
            XCTFail("Missing interleaved buffer data pointer")
            return
        }
        let floatPtr = mData.assumingMemoryBound(to: Float.self)
        for frame in 0..<Int(frameCount) {
            floatPtr[frame * 2] = 0.5
            floatPtr[frame * 2 + 1] = 0.5
        }

        ctx.process(buffer: buffer)

        var out = [Int16](repeating: 0, count: Int(frameCount))
        let readCount = out.withUnsafeMutableBufferPointer { ptr -> UInt32 in
            guard let base = ptr.baseAddress else { return 0 }
            return songpad_ring_read(ring, base, UInt32(frameCount))
        }
        XCTAssertGreaterThan(readCount, 0)
        XCTAssertTrue(out.prefix(Int(readCount)).allSatisfy { $0 > 8_000 })
    }

    func testNon48kHzInputFormatUsesConverter() throws {
        guard let ring = songpad_ring_create(4096) else {
            XCTFail("Failed to allocate ring buffer")
            return
        }
        defer { songpad_ring_destroy(ring) }

        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16_000,
            channels: 1,
            interleaved: false
        ) else {
            XCTFail("Failed to build 16kHz format")
            return
        }

        let ctx = try CaptureTapContext(ringBuffer: ring, inputFormat: format)
        XCTAssertTrue(ctx.usesConverter)
    }
}
