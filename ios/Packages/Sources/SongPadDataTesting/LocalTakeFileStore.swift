import Foundation
import SongPadModel

/// Concrete disk-backed `TakeFileStore` for unit/integration tests using a temporary directory.
public final class LocalTakeFileStore: TakeFileStore, @unchecked Sendable {
    public let rootURL: URL

    public init(rootURL: URL) {
        self.rootURL = rootURL
    }

    public func fileURL(for relativePath: String) -> URL {
        rootURL.appendingPathComponent(relativePath, isDirectory: false)
    }

    @discardableResult
    public func takeDir(takeId: String) -> URL {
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
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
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
}
