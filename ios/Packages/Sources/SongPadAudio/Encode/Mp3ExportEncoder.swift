import CLame
import Foundation
import SongPadModel

/// Exports any `ExportSource` to 192 kbps mono MP3 using `CLame` (when vendored).
public final class Mp3ExportEncoder: AudioExportEncoder, Sendable {
    public let fileExtension = "mp3"
    public let mimeType = AudioFormat.mimeMp3

    public var isAvailable: Bool {
        songpad_lame_is_available() != 0
    }

    private let decoder: PcmDecoder

    public init(decoder: PcmDecoder) {
        self.decoder = decoder
    }

    public func encode(source: ExportSource, to destinationURL: URL, onProgress: @Sendable (Float) -> Void) throws {
        guard isAvailable else {
            throw DomainException(ExportError.encoderUnavailable(format: "MP3"))
        }

        guard let encoder = songpad_lame_create(
            Int32(AudioFormat.sampleRate),
            Int32(AudioFormat.channels),
            Int32(AudioFormat.exportMp3BitrateKbps)
        ) else {
            throw DomainException(ExportError.io(detail: "lame_init failed"))
        }
        defer {
            songpad_lame_destroy(encoder)
        }

        let fm = FileManager.default
        let parent = destinationURL.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)

        let partURL = destinationURL.appendingPathExtension("part")
        if fm.fileExists(atPath: partURL.path) {
            try? fm.removeItem(at: partURL)
        }
        fm.createFile(atPath: partURL.path, contents: nil)

        let chunkLimit = 8192
        let mp3BufferCapacity = 64 * 1024
        var mp3Buffer = [UInt8](repeating: 0, count: mp3BufferCapacity)

        do {
            let handle = try FileHandle(forWritingTo: partURL)
            defer { try? handle.close() }

            try decoder.decode(source: source, onPcm: { samples in
                guard !samples.isEmpty, let base = samples.baseAddress else { return }
                var offset = 0
                while offset < samples.count {
                    let count = min(samples.count - offset, chunkLimit)
                    let written = mp3Buffer.withUnsafeMutableBufferPointer { outBuf -> Int32 in
                        guard let outBase = outBuf.baseAddress else { return -1 }
                        return songpad_lame_encode(
                            encoder,
                            base.advanced(by: offset),
                            Int32(count),
                            outBase,
                            Int32(mp3BufferCapacity)
                        )
                    }
                    if written < 0 {
                        throw DomainException(ExportError.io(detail: "LAME encode failed (\(written))"))
                    }
                    if written > 0 {
                        try handle.write(contentsOf: mp3Buffer[0..<Int(written)])
                    }
                    offset += count
                }
            }, onProgress: onProgress)

            let flushed = mp3Buffer.withUnsafeMutableBufferPointer { outBuf -> Int32 in
                guard let outBase = outBuf.baseAddress else { return -1 }
                return songpad_lame_flush(encoder, outBase, Int32(mp3BufferCapacity))
            }
            if flushed < 0 {
                throw DomainException(ExportError.io(detail: "LAME flush failed (\(flushed))"))
            }
            if flushed > 0 {
                try handle.write(contentsOf: mp3Buffer[0..<Int(flushed)])
            }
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
