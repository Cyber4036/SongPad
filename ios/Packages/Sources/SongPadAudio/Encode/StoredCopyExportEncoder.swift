import Foundation
import SongPadModel

/// Direct copy of the stored audio asset (`.m4a`, `.flac`, `.wav`, `.mp3`).
public final class StoredCopyExportEncoder: AudioExportEncoder, Sendable {
    public let fileExtension = ""
    public let mimeType = ""
    public let isAvailable = true

    private let fileStore: any TakeFileStore

    public init(fileStore: any TakeFileStore) {
        self.fileStore = fileStore
    }

    public func fileExtension(for source: ExportSource) -> String {
        switch source.mimeType {
        case AudioFormat.mimeFlac: return "flac"
        case AudioFormat.mimeM4a: return "m4a"
        case AudioFormat.mimeMp3: return "mp3"
        case AudioFormat.mimeWav: return "wav"
        default:
            let ext = fileStore.fileURL(for: source.relativePath).pathExtension.lowercased()
            return ext.isEmpty ? "wav" : ext
        }
    }

    public func encode(source: ExportSource, to destinationURL: URL, onProgress: @Sendable (Float) -> Void) throws {
        let fm = FileManager.default
        let sourceURL = fileStore.fileURL(for: source.relativePath)
        guard fm.fileExists(atPath: sourceURL.path) else {
            throw DomainException(ExportError.io(detail: "Source file missing: \(source.relativePath)"))
        }

        let parent = destinationURL.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)

        let partURL = destinationURL.appendingPathExtension("part")
        if fm.fileExists(atPath: partURL.path) {
            try? fm.removeItem(at: partURL)
        }

        try fm.copyItem(at: sourceURL, to: partURL)
        if fm.fileExists(atPath: destinationURL.path) {
            _ = try fm.replaceItemAt(destinationURL, withItemAt: partURL)
        } else {
            try fm.moveItem(at: partURL, to: destinationURL)
        }
        onProgress(1.0)
    }
}
