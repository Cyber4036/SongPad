import Foundation
import SongPadModel

/// Canonical 44-byte RIFF/WAVE header for linear PCM.
public enum WavHeader: Sendable {
    public static let headerSize = 44

    public static func makeHeader(
        pcmBytes: Int64,
        sampleRate: Int = AudioFormat.sampleRate,
        channels: Int = AudioFormat.channels,
        bitDepth: Int = AudioFormat.bitDepth
    ) -> Data {
        let clampedDataBytes = UInt32(min(max(pcmBytes, 0), Int64(UInt32.max - 36)))
        let riffSize = clampedDataBytes &+ 36
        let byteRate = UInt32(sampleRate * channels * (bitDepth / 8))
        let blockAlign = UInt16(channels * (bitDepth / 8))

        var data = Data(capacity: headerSize)
        data.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // "RIFF"
        appendLE32(&data, riffSize)
        data.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // "WAVE"
        data.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // "fmt "
        appendLE32(&data, 16) // PCM fmt chunk size
        appendLE16(&data, 1)  // AudioFormat = 1 (PCM)
        appendLE16(&data, UInt16(channels))
        appendLE32(&data, UInt32(sampleRate))
        appendLE32(&data, byteRate)
        appendLE16(&data, blockAlign)
        appendLE16(&data, UInt16(bitDepth))
        data.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // "data"
        appendLE32(&data, clampedDataBytes)
        return data
    }

    private static func appendLE16(_ data: inout Data, _ value: UInt16) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendLE32(_ data: inout Data, _ value: UInt32) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }
}
