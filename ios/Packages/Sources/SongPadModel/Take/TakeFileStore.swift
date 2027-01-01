import Foundation

/// App storage root (`Application Support/SongPad/`), addressed by relative paths derived from `TakePaths`.
public protocol TakeFileStore: Sendable {
    var rootURL: URL { get }
    func fileURL(for relativePath: String) -> URL
    @discardableResult func takeDir(takeId: String) -> URL
    @discardableResult func noteDir(noteId: String) -> URL
    @discardableResult func tmpDir() -> URL
    func takesRoot() -> URL
    func notesRoot() -> URL
    func listTakeDirs() -> [URL]
    @discardableResult func deleteTakeFiles(takeId: String) -> Bool
    @discardableResult func deleteNoteFiles(noteId: String) -> Bool
    @discardableResult func commitPcm(takeId: String) -> Bool
    func exists(_ relativePath: String) -> Bool
    func size(_ relativePath: String) -> Int64
}
