import Foundation
import SongPadModel

/// Disk-backed `TakeFileStore` rooted at `Application Support/SongPad/` with iCloud backup exclusion
/// enforced on `takes/`, `tmp/`, and `exports/`.
public final class FileTakeFileStore: TakeFileStore, @unchecked Sendable {
    public static let exportsDirName = "exports"

    public let rootURL: URL

    public static func defaultRootURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("SongPad", isDirectory: true)
    }

    public init(rootURL: URL = FileTakeFileStore.defaultRootURL()) {
        self.rootURL = rootURL
        ensureBackupExcludedDirectory(takesRoot())
        ensureBackupExcludedDirectory(rootURL.appendingPathComponent(TakePaths.tmpDir, isDirectory: true))
        ensureBackupExcludedDirectory(exportsDirURL())
    }

    public func fileURL(for relativePath: String) -> URL {
        rootURL.appendingPathComponent(relativePath, isDirectory: false)
    }

    @discardableResult
    public func takeDir(takeId: String) -> URL {
        ensureBackupExcludedDirectory(takesRoot())
        let dir = rootURL.appendingPathComponent(TakePaths.takeDir(takeId), isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @discardableResult
    public func noteDir(noteId: String) -> URL {
        let dir = rootURL.appendingPathComponent(TakePaths.noteDir(noteId), isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @discardableResult
    public func tmpDir() -> URL {
        let dir = rootURL.appendingPathComponent(TakePaths.tmpDir, isDirectory: true)
        ensureBackupExcludedDirectory(dir)
        return dir
    }

    @discardableResult
    public func exportsDir() -> URL {
        let dir = exportsDirURL()
        ensureBackupExcludedDirectory(dir)
        return dir
    }

    public func takesRoot() -> URL {
        rootURL.appendingPathComponent(TakePaths.takesDir, isDirectory: true)
    }

    public func notesRoot() -> URL {
        rootURL.appendingPathComponent(TakePaths.notesDir, isDirectory: true)
    }

    public func listTakeDirs() -> [URL] {
        let fm = FileManager.default
        let root = takesRoot()
        guard let urls = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
    }

    @discardableResult
    public func deleteTakeFiles(takeId: String) -> Bool {
        let dir = rootURL.appendingPathComponent(TakePaths.takeDir(takeId), isDirectory: true)
        do {
            if FileManager.default.fileExists(atPath: dir.path) {
                try FileManager.default.removeItem(at: dir)
            }
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    public func deleteNoteFiles(noteId: String) -> Bool {
        let dir = rootURL.appendingPathComponent(TakePaths.noteDir(noteId), isDirectory: true)
        do {
            if FileManager.default.fileExists(atPath: dir.path) {
                try FileManager.default.removeItem(at: dir)
            }
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    public func commitPcm(takeId: String) -> Bool {
        let fm = FileManager.default
        let tmp = fileURL(for: TakePaths.pcmTmp(takeId))
        let dst = fileURL(for: TakePaths.pcm(takeId))
        guard fm.fileExists(atPath: tmp.path) else {
            return fm.fileExists(atPath: dst.path)
        }
        do {
            if fm.fileExists(atPath: dst.path) {
                _ = try fm.replaceItemAt(dst, withItemAt: tmp)
            } else {
                try fm.moveItem(at: tmp, to: dst)
            }
            return true
        } catch {
            return false
        }
    }

    public func exists(_ relativePath: String) -> Bool {
        FileManager.default.fileExists(atPath: fileURL(for: relativePath).path)
    }

    public func size(_ relativePath: String) -> Int64 {
        let path = fileURL(for: relativePath).path
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let number = attrs[.size] as? NSNumber else {
            return 0
        }
        return number.int64Value
    }

    private func exportsDirURL() -> URL {
        rootURL.appendingPathComponent(Self.exportsDirName, isDirectory: true)
    }

    private func ensureBackupExcludedDirectory(_ url: URL) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        }
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)
    }
}
