import Foundation
import SongPadModel

/// Probes available capacity on the app storage volume using `volumeAvailableCapacityForImportantUsageKey`.
public final class AppleStorageProbe: StorageProbe, Sendable {
    private let rootURL: URL

    public init(rootURL: URL) {
        self.rootURL = rootURL
    }

    public func freeBytes() -> Int64 {
        let fm = FileManager.default
        var probeURL = rootURL
        while !fm.fileExists(atPath: probeURL.path) {
            let parent = probeURL.deletingLastPathComponent()
            if parent.path == probeURL.path { break }
            probeURL = parent
        }

        if let values = try? probeURL.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
        ) {
            if let important = values.volumeAvailableCapacityForImportantUsage, important > 0 {
                return important
            }
            if let available = values.volumeAvailableCapacity {
                return Int64(available)
            }
        }

        if let attrs = try? fm.attributesOfFileSystem(forPath: probeURL.path),
           let free = (attrs[.systemFreeSize] as? NSNumber)?.int64Value {
            return free
        }

        return Int64.max
    }
}
