import Foundation
import SongPadModel

#if canImport(AudioToolbox)
import AudioToolbox
#endif

/// Transcodes headerless 48 kHz · 16-bit · mono PCM to AAC-LC 128 kbps `.m4a` (Standard)
/// or native `kAudioFormatFLAC` `.flac` (Lossless) via `AudioToolbox` `ExtAudioFile`.
public final class ExtAudioFileTranscoder: Sendable {
    public struct Output: Sendable, Equatable {
        public let fileURL: URL
        public let mimeType: String
        public let byteSize: Int64
        public let durationUs: Int64

        public init(fileURL: URL, mimeType: String, byteSize: Int64, durationUs: Int64) {
            self.fileURL = fileURL
            self.mimeType = mimeType
            self.byteSize = byteSize
            self.durationUs = durationUs
        }
    }

    public init() {}

    public func transcode(pcmURL: URL, mode: QualityMode, destinationURL: URL) throws -> Output {
        #if canImport(AudioToolbox)
        let fm = FileManager.default
        guard fm.fileExists(atPath: pcmURL.path) else {
            throw DomainException(DataError.io(detail: "PCM source missing: \(pcmURL.lastPathComponent)"))
        }

        let parent = destinationURL.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)

        let partURL = destinationURL.appendingPathExtension("part")
        if fm.fileExists(atPath: partURL.path) {
            try? fm.removeItem(at: partURL)
        }

        let fileType: AudioFileTypeID
        var destFormat = AudioStreamBasicDescription()
        destFormat.mSampleRate = Float64(AudioFormat.sampleRate)
        destFormat.mChannelsPerFrame = UInt32(AudioFormat.channels)

        switch mode {
        case .standard:
            fileType = kAudioFileM4AType
            destFormat.mFormatID = kAudioFormatMPEG4AAC
            destFormat.mFormatFlags = UInt32(MPEG4ObjectID.AAC_LC.rawValue)
        case .lossless:
            fileType = kAudioFileFLACType
            destFormat.mFormatID = kAudioFormatFLAC
            destFormat.mFormatFlags = 0
        }

        var extFile: ExtAudioFileRef?
        let createStatus = ExtAudioFileCreateWithURL(
            partURL as CFURL,
            fileType,
            &destFormat,
            nil,
            AudioFileFlags.eraseFile.rawValue,
            &extFile
        )
        guard createStatus == noErr, let activeExtFile = extFile else {
            throw DomainException(DataError.io(detail: "ExtAudioFileCreateWithURL failed (OSStatus \(createStatus))"))
        }

        let disposeExtFile: () -> Void = {
            if let ref = extFile {
                extFile = nil
                ExtAudioFileDispose(ref)
            }
        }

        var writeSucceeded = false
        defer {
            disposeExtFile()
            if !writeSucceeded {
                try? fm.removeItem(at: partURL)
            }
        }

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

        let clientFmtStatus = ExtAudioFileSetProperty(
            activeExtFile,
            kExtAudioFileProperty_ClientDataFormat,
            UInt32(MemoryLayout<AudioStreamBasicDescription>.size),
            &clientFormat
        )
        guard clientFmtStatus == noErr else {
            throw DomainException(DataError.io(detail: "ExtAudioFileSetProperty client format failed (\(clientFmtStatus))"))
        }

        if mode == .standard {
            var converter: AudioConverterRef?
            var convSize = UInt32(MemoryLayout<AudioConverterRef?>.size)
            if ExtAudioFileGetProperty(activeExtFile, kExtAudioFileProperty_AudioConverter, &convSize, &converter) == noErr,
               let converter {
                var bitRate = UInt32(AudioFormat.standardAacBitrate)
                _ = AudioConverterSetProperty(
                    converter,
                    kAudioConverterEncodeBitRate,
                    UInt32(MemoryLayout<UInt32>.size),
                    &bitRate
                )
                var nullConfig: CFPropertyList? = nil
                _ = ExtAudioFileSetProperty(
                    activeExtFile,
                    kExtAudioFileProperty_ConverterConfig,
                    UInt32(MemoryLayout<CFPropertyList?>.size),
                    &nullConfig
                )
            }
        }

        let inputHandle = try FileHandle(forReadingFrom: pcmURL)
        defer { try? inputHandle.close() }

        let chunkFrames = 8192
        let chunkBytes = chunkFrames * AudioFormat.bytesPerFrame
        var totalFramesWritten: Int64 = 0

        while true {
            guard let chunk = try inputHandle.read(upToCount: chunkBytes), !chunk.isEmpty else {
                break
            }
            let validBytes = chunk.count & ~1
            guard validBytes > 0 else { continue }
            let frameCount = UInt32(validBytes / AudioFormat.bytesPerFrame)

            let status: OSStatus = chunk.withUnsafeBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return noErr }
                var bufferList = AudioBufferList(
                    mNumberBuffers: 1,
                    mBuffers: AudioBuffer(
                        mNumberChannels: 1,
                        mDataByteSize: UInt32(validBytes),
                        mData: UnsafeMutableRawPointer(mutating: base)
                    )
                )
                return ExtAudioFileWrite(activeExtFile, frameCount, &bufferList)
            }
            guard status == noErr else {
                throw DomainException(DataError.io(detail: "ExtAudioFileWrite failed (OSStatus \(status))"))
            }
            totalFramesWritten += Int64(frameCount)
        }

        writeSucceeded = true
        // Dispose once before reading metadata/moving file so headers & trailing frames flush.
        disposeExtFile()

        if fm.fileExists(atPath: destinationURL.path) {
            _ = try fm.replaceItemAt(destinationURL, withItemAt: partURL)
        } else {
            try fm.moveItem(at: partURL, to: destinationURL)
        }

        let byteSize = (try? fm.attributesOfItem(atPath: destinationURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        let durationUs = Self.readDurationUs(at: destinationURL) ?? (totalFramesWritten * 1_000_000 / Int64(AudioFormat.sampleRate))

        return Output(
            fileURL: destinationURL,
            mimeType: mode.storedMime,
            byteSize: byteSize,
            durationUs: durationUs
        )
        #else
        throw DomainException(DataError.io(detail: "AudioToolbox unavailable"))
        #endif
    }

    public static func verify(output: Output, pcmBytes: Int64) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: output.fileURL.path), output.byteSize >= 64 else {
            return false
        }
        if output.mimeType == AudioFormat.mimeFlac && !hasFlacMagic(at: output.fileURL) {
            return false
        }
        if output.mimeType == AudioFormat.mimeM4a && !hasMp4FtypMagic(at: output.fileURL) {
            return false
        }
        let expectedUs = (pcmBytes / Int64(AudioFormat.bytesPerFrame)) * 1_000_000 / Int64(AudioFormat.sampleRate)
        return abs(output.durationUs - expectedUs) <= 250_000
    }

    public static func hasFlacMagic(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let bytes = try? handle.read(upToCount: 4), bytes.count == 4 else { return false }
        // "fLaC"
        return bytes[0] == 0x66 && bytes[1] == 0x4C && bytes[2] == 0x61 && bytes[3] == 0x43
    }

    public static func hasMp4FtypMagic(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let bytes = try? handle.read(upToCount: 8), bytes.count == 8 else { return false }
        // "ftyp" at offset 4
        return bytes[4] == 0x66 && bytes[5] == 0x74 && bytes[6] == 0x79 && bytes[7] == 0x70
    }

    private static func readDurationUs(at url: URL) -> Int64? {
        #if canImport(AudioToolbox)
        var extFile: ExtAudioFileRef?
        guard ExtAudioFileOpenURL(url as CFURL, &extFile) == noErr, let extFile else {
            return nil
        }
        defer { ExtAudioFileDispose(extFile) }

        var frames: Int64 = 0
        var framesSize = UInt32(MemoryLayout<Int64>.size)
        guard ExtAudioFileGetProperty(extFile, kExtAudioFileProperty_FileLengthFrames, &framesSize, &frames) == noErr else {
            return nil
        }

        var fileFormat = AudioStreamBasicDescription()
        var fmtSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard ExtAudioFileGetProperty(extFile, kExtAudioFileProperty_FileDataFormat, &fmtSize, &fileFormat) == noErr,
              fileFormat.mSampleRate > 0 else {
            return nil
        }

        return Int64((Double(frames) / fileFormat.mSampleRate) * 1_000_000.0)
        #else
        return nil
        #endif
    }
}
