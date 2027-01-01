import Foundation

/// The one capture format: 48 kHz · 16-bit · mono · linear PCM.
public enum AudioFormat: Sendable {
    public static let sampleRate: Int = 48_000
    public static let bitDepth: Int = 16
    public static let channels: Int = 1
    public static let bytesPerSample: Int = bitDepth / 8
    public static let bytesPerFrame: Int = bytesPerSample * channels

    /// 96 bytes per millisecond at 48 kHz · 16-bit · mono.
    public static let bytesPerMs: Int64 = Int64(sampleRate * bytesPerFrame / 1000)
    public static let bytesPerSecond: Int64 = Int64(sampleRate * bytesPerFrame)

    public static let mimeRawPcm = "audio/x-songpad-pcm"
    public static let mimeM4a = "audio/mp4"
    public static let mimeFlac = "audio/flac"
    public static let mimeWav = "audio/wav"
    public static let mimeMp3 = "audio/mpeg"
    public static let mimeMidi = "audio/midi"
    public static let mimeSongpadProject = "application/vnd.songpad.project"

    public static let standardAacBitrate: Int = 128_000
    public static let exportMp3BitrateKbps: Int = 192

    /// Recording is refused below 100 MB.
    public static let lowStorageBytes: Int64 = 100 * 1024 * 1024
    public static let criticalStorageBytes: Int64 = 20 * 1024 * 1024

    /// Recovery discards candidates under 1 second as noise.
    public static let minRecoverableMs: Int64 = 1_000

    public static func durationMsForBytes(_ byteLength: Int64) -> Int64 {
        byteLength / bytesPerMs
    }

    public static func framesForBytes(_ byteLength: Int64) -> Int64 {
        byteLength / Int64(bytesPerFrame)
    }

    public static func bytesForFrames(_ frames: Int64) -> Int64 {
        frames * Int64(bytesPerFrame)
    }

    public static func framesToMs(_ frames: Int64) -> Int64 {
        frames * 1_000 / Int64(sampleRate)
    }

    public static func msToFrames(_ ms: Int64) -> Int64 {
        ms * Int64(sampleRate) / 1_000
    }
}

/// Per-take quality mode carried by `AudioAsset.mimeType`; applies to NEW recordings only.
public enum QualityMode: String, Sendable, Codable, CaseIterable, Hashable {
    case standard = "STANDARD"
    case lossless = "LOSSLESS"

    public var storedMime: String {
        switch self {
        case .standard: return AudioFormat.mimeM4a
        case .lossless: return AudioFormat.mimeFlac
        }
    }

    public var fileName: String {
        switch self {
        case .standard: return TakePaths.audioM4a
        case .lossless: return TakePaths.audioFlac
        }
    }

    public var approxMbPerMin: Double {
        switch self {
        case .standard: return 0.96
        case .lossless: return 2.9
        }
    }
}
