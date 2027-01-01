import Foundation
import SongPadModel

public struct PianoManifest: Codable, Sendable, Equatable {
    public let regions: [PianoManifestRegion]

    public init(regions: [PianoManifestRegion]) {
        self.regions = regions
    }
}

public struct PianoManifestRegion: Codable, Sendable, Equatable {
    public let file: String
    public let lokey: Int32
    public let hikey: Int32
    public let rootNote: Int32
    public let sampleRate: Int32
    public let totalFrames: Int64
    public let looped: Bool
    public let loopStartFrame: Int64
    public let loopEndFrame: Int64

    public init(
        file: String,
        lokey: Int32,
        hikey: Int32,
        rootNote: Int32,
        sampleRate: Int32,
        totalFrames: Int64,
        looped: Bool,
        loopStartFrame: Int64,
        loopEndFrame: Int64
    ) {
        self.file = file
        self.lokey = lokey
        self.hikey = hikey
        self.rootNote = rootNote
        self.sampleRate = sampleRate
        self.totalFrames = totalFrames
        self.looped = looped
        self.loopStartFrame = loopStartFrame
        self.loopEndFrame = loopEndFrame
    }
}

public struct LoadedPianoRegion: Sendable, Equatable {
    public let metadata: PianoManifestRegion
    public let pcm: [Int16]

    public init(metadata: PianoManifestRegion, pcm: [Int16]) {
        self.metadata = metadata
        self.pcm = pcm
    }
}

/// Loads `manifest.json` and the 26 vendored 48 kHz mono `.pcm` piano regions.
public final class PianoRegionLoader: Sendable {
    private let directoryURL: URL?

    public init(directoryURL: URL? = nil) {
        self.directoryURL = directoryURL
    }

    public func resolvedDirectoryURL() -> URL? {
        if let directoryURL {
            return directoryURL
        }
        if let bundlePiano = Bundle.main.resourceURL?.appendingPathComponent("piano", isDirectory: true),
           FileManager.default.fileExists(atPath: bundlePiano.appendingPathComponent("manifest.json").path) {
            return bundlePiano
        }
        return nil
    }

    public func loadManifest() throws -> PianoManifest {
        guard let dir = resolvedDirectoryURL() else {
            throw DomainException(PianoError.streamOpenFailed(detail: "Piano assets directory not found"))
        }
        let manifestURL = dir.appendingPathComponent("manifest.json")
        let data = try Data(contentsOf: manifestURL)
        return try JSONDecoder().decode(PianoManifest.self, from: data)
    }

    public func loadRegions() throws -> [LoadedPianoRegion] {
        guard let dir = resolvedDirectoryURL() else {
            throw DomainException(PianoError.streamOpenFailed(detail: "Piano assets directory not found"))
        }
        let manifest = try loadManifest()
        var loaded: [LoadedPianoRegion] = []
        loaded.reserveCapacity(manifest.regions.count)

        for entry in manifest.regions {
            let pcmURL = dir.appendingPathComponent(entry.file)
            let bytes = try Data(contentsOf: pcmURL)
            let sampleCount = bytes.count / 2
            var samples = [Int16](repeating: 0, count: sampleCount)
            bytes.withUnsafeBytes { raw in
                for i in 0..<sampleCount {
                    let lo = UInt16(raw[i * 2])
                    let hi = UInt16(raw[i * 2 + 1]) << 8
                    samples[i] = Int16(bitPattern: lo | hi)
                }
            }
            loaded.append(LoadedPianoRegion(metadata: entry, pcm: samples))
        }
        return loaded
    }
}
