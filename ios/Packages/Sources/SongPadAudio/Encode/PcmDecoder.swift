import Foundation
import SongPadModel

#if canImport(AudioToolbox)
import AudioToolbox
#endif

/// Decodes stored audio assets (`.pcm`, `.wav`, `.m4a`, `.flac`, `.mp3`) into 48 kHz · 16-bit · mono PCM.
/// Fails gracefully with `DataError.io("Unsupported audio codec...")` for `.ogg` and other unsupported codecs.
public final class PcmDecoder: Sendable {
    private let fileStore: any TakeFileStore

    public init(fileStore: any TakeFileStore) {
        self.fileStore = fileStore
    }

    public func decode(
        source: ExportSource,
        onPcm: (UnsafeBufferPointer<Int16>) throws -> Void,
        onProgress: @Sendable (Float) -> Void = { _ in }
    ) throws {
        let url = fileStore.fileURL(for: source.relativePath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw DomainException(DataError.io(detail: "Audio file missing: \(source.relativePath)"))
        }

        if isUnsupportedOgg(url: url, mimeType: source.mimeType) {
            throw DomainException(DataError.io(detail: "Unsupported audio codec: Ogg Vorbis (.ogg) is not supported on iOS"))
        }

        let ext = url.pathExtension.lowercased()
        if source.mimeType == AudioFormat.mimeRawPcm || ext == "pcm" || url.lastPathComponent.hasSuffix(".pcm.tmp") {
            try readRawPcm(url: url, onPcm: onPcm, onProgress: onProgress)
            return
        }

        if source.mimeType == AudioFormat.mimeWav || ext == "wav" {
            if try tryReadCanonicalWav(url: url, onPcm: onPcm, onProgress: onProgress) {
                return
            }
        }

        try decodeViaExtAudioFile(url: url, onPcm: onPcm, onProgress: onProgress)
    }

    private func isUnsupportedOgg(url: URL, mimeType: String) -> Bool {
        let lowerMime = mimeType.lowercased()
        if lowerMime == "audio/ogg" || lowerMime == "application/ogg" || lowerMime.contains("vorbis") || lowerMime.contains("opus") {
            return true
        }
        let ext = url.pathExtension.lowercased()
        if ext == "ogg" || ext == "oga" || ext == "opus" {
            return true
        }
        if let handle = try? FileHandle(forReadingFrom: url) {
            defer { try? handle.close() }
            if let magic = try? handle.read(upToCount: 4), magic.count == 4 {
                // "OggS"
                if magic[0] == 0x4F && magic[1] == 0x67 && magic[2] == 0x67 && magic[3] == 0x53 {
                    return true
                }
            }
        }
        return false
    }

    private func readRawPcm(
        url: URL,
        onPcm: (UnsafeBufferPointer<Int16>) throws -> Void,
        onProgress: @Sendable (Float) -> Void
    ) throws {
        let totalSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var done: Int64 = 0
        var samplesBuffer = [Int16]()
        let chunkBytes = 16_384

        while true {
            guard let data = try handle.read(upToCount: chunkBytes), !data.isEmpty else {
                break
            }
            let sampleCount = data.count / 2
            if sampleCount > 0 {
                if samplesBuffer.count < sampleCount {
                    samplesBuffer = [Int16](repeating: 0, count: sampleCount)
                }
                data.withUnsafeBytes { raw in
                    for i in 0..<sampleCount {
                        let lo = UInt16(raw[i * 2])
                        let hi = UInt16(raw[i * 2 + 1]) << 8
                        samplesBuffer[i] = Int16(bitPattern: lo | hi)
                    }
                }
                try samplesBuffer.withUnsafeBufferPointer { ptr in
                    try onPcm(UnsafeBufferPointer(start: ptr.baseAddress, count: sampleCount))
                }
            }
            done += Int64(data.count)
            if totalSize > 0 {
                onProgress(min(max(Float(done) / Float(totalSize), 0), 1))
            }
        }
        onProgress(1.0)
    }

    private func tryReadCanonicalWav(
        url: URL,
        onPcm: (UnsafeBufferPointer<Int16>) throws -> Void,
        onProgress: @Sendable (Float) -> Void
    ) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        guard let riffHeader = try handle.read(upToCount: 12), riffHeader.count == 12 else {
            throw DomainException(DataError.io(detail: "Unsupported audio codec: truncated WAV header"))
        }
        guard String(bytes: riffHeader[0..<4], encoding: .ascii) == "RIFF",
              String(bytes: riffHeader[8..<12], encoding: .ascii) == "WAVE" else {
            return false
        }

        var audioFormat: UInt16 = 0
        var channels: UInt16 = 0
        var sampleRate: UInt32 = 0
        var bitsPerSample: UInt16 = 0
        var dataOffset: UInt64 = 0
        var dataSize: UInt64 = 0

        var cursor: UInt64 = 12
        while true {
            try handle.seek(toOffset: cursor)
            guard let chunkHdr = try handle.read(upToCount: 8), chunkHdr.count == 8 else { break }
            let id = String(bytes: chunkHdr[0..<4], encoding: .ascii) ?? ""
            let size = UInt64(readLE32(chunkHdr, offset: 4))
            let bodyOffset = cursor + 8

            if id == "fmt " && size >= 16 {
                guard let fmt = try handle.read(upToCount: 16), fmt.count == 16 else { break }
                audioFormat = readLE16(fmt, offset: 0)
                channels = readLE16(fmt, offset: 2)
                sampleRate = readLE32(fmt, offset: 4)
                bitsPerSample = readLE16(fmt, offset: 14)
            } else if id == "data" {
                dataOffset = bodyOffset
                dataSize = size
                break
            }
            let paddedSize = size + (size & 1)
            cursor = bodyOffset + paddedSize
        }

        guard audioFormat == 1,
              sampleRate == UInt32(AudioFormat.sampleRate),
              bitsPerSample == 16,
              channels >= 1,
              dataOffset > 0 else {
            return false
        }

        let fileSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.uint64Value ?? 0
        let remaining = fileSize > dataOffset ? min(dataSize, fileSize - dataOffset) : 0
        try handle.seek(toOffset: dataOffset)

        var bytesRead: UInt64 = 0
        var monoBuffer = [Int16]()
        let frameAlign = Int(channels) * 2
        let readChunkSize = max(frameAlign, (16_384 / frameAlign) * frameAlign)

        while bytesRead < remaining {
            let toRead = Int(min(UInt64(readChunkSize), remaining - bytesRead))
            guard let chunk = try handle.read(upToCount: toRead), !chunk.isEmpty else { break }
            let frames = chunk.count / frameAlign
            if frames > 0 {
                if monoBuffer.count < frames {
                    monoBuffer = [Int16](repeating: 0, count: frames)
                }
                chunk.withUnsafeBytes { raw in
                    let ch = Int(channels)
                    for f in 0..<frames {
                        if ch == 1 {
                            let lo = UInt16(raw[f * 2])
                            let hi = UInt16(raw[f * 2 + 1]) << 8
                            monoBuffer[f] = Int16(bitPattern: lo | hi)
                        } else {
                            var sum = 0
                            for c in 0..<ch {
                                let base = (f * ch + c) * 2
                                let lo = UInt16(raw[base])
                                let hi = UInt16(raw[base + 1]) << 8
                                sum += Int(Int16(bitPattern: lo | hi))
                            }
                            let avg = min(max(sum / ch, Int(Int16.min)), Int(Int16.max))
                            monoBuffer[f] = Int16(avg)
                        }
                    }
                }
                try monoBuffer.withUnsafeBufferPointer { ptr in
                    try onPcm(UnsafeBufferPointer(start: ptr.baseAddress, count: frames))
                }
            }
            bytesRead += UInt64(chunk.count)
            if remaining > 0 {
                onProgress(min(max(Float(bytesRead) / Float(remaining), 0), 1))
            }
        }
        onProgress(1.0)
        return true
    }

    private func decodeViaExtAudioFile(
        url: URL,
        onPcm: (UnsafeBufferPointer<Int16>) throws -> Void,
        onProgress: @Sendable (Float) -> Void
    ) throws {
        #if canImport(AudioToolbox)
        var extFile: ExtAudioFileRef?
        let openStatus = ExtAudioFileOpenURL(url as CFURL, &extFile)
        guard openStatus == noErr, let extFile else {
            throw DomainException(DataError.io(detail: "Unsupported audio codec or unreadable file (OSStatus \(openStatus))"))
        }
        defer {
            ExtAudioFileDispose(extFile)
        }

        var totalFrames: Int64 = 0
        var propSize = UInt32(MemoryLayout<Int64>.size)
        _ = ExtAudioFileGetProperty(extFile, kExtAudioFileProperty_FileLengthFrames, &propSize, &totalFrames)

        var clientFormat = AudioStreamBasicDescription(
            mSampleRate: Float64(AudioFormat.sampleRate),
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 2,
            mFramesPerPacket: 1,
            mBytesPerFrame: 2,
            mChannelsPerFrame: 1,
            mBitsPerChannel: 16,
            mReserved: 0
        )

        let setFmtStatus = ExtAudioFileSetProperty(
            extFile,
            kExtAudioFileProperty_ClientDataFormat,
            UInt32(MemoryLayout<AudioStreamBasicDescription>.size),
            &clientFormat
        )
        guard setFmtStatus == noErr else {
            throw DomainException(DataError.io(detail: "Unsupported audio codec (client format status \(setFmtStatus))"))
        }

        let chunkFrames = 8192
        var pcmBuffer = [Int16](repeating: 0, count: chunkFrames)
        var framesDecoded: Int64 = 0

        while true {
            var frameCount = UInt32(chunkFrames)
            let readStatus: OSStatus = pcmBuffer.withUnsafeMutableBytes { rawBuf in
                var bufferList = AudioBufferList(
                    mNumberBuffers: 1,
                    mBuffers: AudioBuffer(
                        mNumberChannels: 1,
                        mDataByteSize: UInt32(rawBuf.count),
                        mData: rawBuf.baseAddress
                    )
                )
                return ExtAudioFileRead(extFile, &frameCount, &bufferList)
            }

            guard readStatus == noErr else {
                throw DomainException(DataError.io(detail: "Unsupported audio codec: decode failed (OSStatus \(readStatus))"))
            }
            if frameCount == 0 {
                break
            }

            let count = Int(frameCount)
            try pcmBuffer.withUnsafeBufferPointer { ptr in
                try onPcm(UnsafeBufferPointer(start: ptr.baseAddress, count: count))
            }

            framesDecoded += Int64(count)
            if totalFrames > 0 {
                onProgress(min(max(Float(framesDecoded) / Float(totalFrames), 0), 1))
            }
        }
        onProgress(1.0)
        #else
        throw DomainException(DataError.io(detail: "Unsupported audio codec: AudioToolbox unavailable"))
        #endif
    }

    private func readLE16(_ data: Data, offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private func readLE32(_ data: Data, offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}
