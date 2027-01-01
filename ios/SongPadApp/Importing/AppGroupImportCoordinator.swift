import FeatureExport
import Foundation
import SongPadModel

public enum AppGroupImportConstants: Sendable {
    public static let appGroupIdentifier = "group.com.songpad.app"
    public static let stagedImportsDirectoryName = "staged_imports"
    public static let manifestFileName = "manifest.json"
}

public struct StagedAppGroupManifest: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable {
        public let fileName: String
        public let displayName: String
        public let mimeType: String?

        public init(fileName: String, displayName: String, mimeType: String? = nil) {
            self.fileName = fileName
            self.displayName = displayName
            self.mimeType = mimeType
        }
    }

    public let batchId: String
    public let createdAtMillis: Int64
    public let items: [Entry]

    public init(batchId: String, createdAtMillis: Int64, items: [Entry]) {
        self.batchId = batchId
        self.createdAtMillis = createdAtMillis
        self.items = items
    }
}

/// Coordinates staged imports arriving via the Share Extension (`group.com.songpad.app/staged_imports/`)
/// as well as external file URLs opened via `.onOpenURL` with security-scoped resource handling.
public final class AppGroupImportCoordinator: @unchecked Sendable {
    private let customStagingRootURL: URL?
    private let logger: any Logger
    private let lock = NSLock()
    private var isDraining = false

    public init(
        stagingRootURL: URL? = nil,
        logger: any Logger = NoopLogger.shared
    ) {
        self.customStagingRootURL = stagingRootURL
        self.logger = logger
    }

    public func resolvedStagingRootURL() -> URL? {
        if let customStagingRootURL {
            return customStagingRootURL
        }
        return FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: AppGroupImportConstants.appGroupIdentifier)?
            .appendingPathComponent(AppGroupImportConstants.stagedImportsDirectoryName, isDirectory: true)
    }

    @MainActor
    @discardableResult
    public func drainStagedImports(into importStore: ImportStore) async -> Bool {
        guard let rootURL = resolvedStagingRootURL() else {
            return false
        }

        guard beginDraining() else {
            return false
        }
        defer {
            endDraining()
        }

        let fm = FileManager.default
        guard fm.fileExists(atPath: rootURL.path) else {
            return false
        }

        let entries = (try? fm.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey, .creationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        let batchDirs = entries
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        guard !batchDirs.isEmpty else {
            return false
        }

        var collectedPayloads: [(data: Data, displayName: String, mimeType: String?)] = []
        var consumedBatchDirs: [URL] = []

        for batchDir in batchDirs {
            let manifestURL = batchDir.appendingPathComponent(AppGroupImportConstants.manifestFileName, isDirectory: false)
            if let manifestData = try? Data(contentsOf: manifestURL),
               let manifest = try? JSONDecoder().decode(StagedAppGroupManifest.self, from: manifestData) {
                for entry in manifest.items {
                    let fileURL = batchDir.appendingPathComponent(entry.fileName, isDirectory: false)
                    if let data = try? Data(contentsOf: fileURL), !data.isEmpty {
                        collectedPayloads.append((data: data, displayName: entry.displayName, mimeType: entry.mimeType))
                    }
                }
                consumedBatchDirs.append(batchDir)
            } else {
                // Fallback: stage any regular non-manifest files found inside the batch directory.
                let files = (try? fm.contentsOfDirectory(
                    at: batchDir,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles]
                )) ?? []
                for fileURL in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                    guard fileURL.lastPathComponent != AppGroupImportConstants.manifestFileName else { continue }
                    if (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                       let data = try? Data(contentsOf: fileURL), !data.isEmpty {
                        collectedPayloads.append((data: data, displayName: fileURL.lastPathComponent, mimeType: nil))
                    }
                }
                consumedBatchDirs.append(batchDir)
            }
        }

        for batchDir in consumedBatchDirs {
            try? fm.removeItem(at: batchDir)
        }

        guard !collectedPayloads.isEmpty else {
            return false
        }

        await importStore.stageDataItems(collectedPayloads)
        return true
    }

    @MainActor
    @discardableResult
    public func handleIncomingFileURL(_ url: URL, into importStore: ImportStore) async -> Bool {
        guard url.isFileURL else {
            return false
        }
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        await importStore.stageURLs([url])
        return true
    }

    private func beginDraining() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if isDraining {
            return false
        }
        isDraining = true
        return true
    }

    private func endDraining() {
        lock.lock()
        isDraining = false
        lock.unlock()
    }
}
