import Foundation
import SongPadModel

/// Exports any `ExportSource` to canonical 48 kHz · 16-bit · mono WAV (44-byte RIFF + little-endian PCM).
public final class WavExportEncoder: AudioExportEncoder, Sendable {
    public let fileExtension = "wav"
    public let mimeType = AudioFormat.mimeWav
    public let isAvailable = true

    private let decoder: PcmDecoder

    public init(decoder: PcmDecoder) {
        self.decoder = decoder
    }

    public func encode(source: ExportSource, to destinationURL: URL, onProgress: @Sendable (Float) -> Void) throws {
        let fm = FileManager.default
        let parent = destinationURL.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)

        let partURL = destinationURL.appendingPathExtension("part")
        if fm.fileExists(atPath: partURL.path) {
            try? fm.removeItem(at: partURL)
        }

        let placeholderHeader = WavHeader.makeHeader(pcmBytes: 0)
        try placeholderHeader.write(to: partURL)

        var totalPcmBytes: Int64 = 0
        do {
            let handle = try FileHandle(forUpdating: partURL)
            defer { try? handle.close() }
            try handle.seekToEnd()

            var scratch = [UInt8]()
            try decoder.decode(source: source, onPcm: { samples in
                guard !samples.isEmpty else { return }
                let byteCount = samples.count * 2
                if scratch.count < byteCount {
                    scratch = [UInt8](repeating: 0, count: byteCount)
                }
                for i in 0..<samples.count {
                    let le = samples[i].littleEndian
                    scratch[i * 2] = UInt8(truncatingIfNeeded: le)
                    scratch[i * 2 + 1] = UInt8(truncatingIfNeeded: le >> 8)
                }
                try handle.write(contentsOf: scratch[0..<byteCount])
                totalPcmBytes += Int64(byteCount)
            }, onProgress: onProgress)

            let finalHeader = WavHeader.makeHeader(pcmBytes: totalPcmBytes)
            try handle.seek(toOffset: 0)
            try handle.write(contentsOf: finalHeader)
            try handle.synchronize()
        } catch {
            try? fm.removeItem(at: partURL)
            throw error
        }

        if fm.fileExists(atPath: destinationURL.path) {
            _ = try fm.replaceItemAt(destinationURL, withItemAt: partURL)
        } else {
            try fm.moveItem(at: partURL, to: destinationURL)
        }
    }
}
