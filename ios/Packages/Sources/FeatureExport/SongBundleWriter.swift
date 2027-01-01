import Foundation
import SongPadModel
import ZIPFoundation

public enum SongBundleWriterError: Error, Sendable {
    case aborted
    case openArchiveFailed(URL)
    case unreadableSource(URL)
}

/// Writes `.songpad` / `.zip` bundles using `ZIPFoundation` with `Archive` strictly confined
/// inside synchronous local scopes (never crossing Swift 6 actor or concurrency boundaries).
public final class SongBundleWriter: Sendable {
    public static let bufferSize = 16 * 1024

    public enum Entry: Sendable {
        case text(path: String, content: String)
        case data(path: String, data: Data, stored: Bool)
        case file(path: String, fileURL: URL, stored: Bool)

        public var path: String {
            switch self {
            case .text(let path, _), .data(let path, _, _), .file(let path, _, _):
                return path
            }
        }
    }

    public struct ReadEntry: Sendable, Equatable {
        public let path: String
        public let isCompressed: Bool
        public let data: Data

        public init(path: String, isCompressed: Bool, data: Data) {
            self.path = path
            self.isCompressed = isCompressed
            self.data = data
        }
    }

    public init() {}

    /// Reads all file entries synchronously from a `.songpad` / `.zip` archive (confining `Archive` locally).
    public func readEntries(at archiveURL: URL) throws -> [ReadEntry] {
        let archive = try Archive(url: archiveURL, accessMode: .read)
        var result: [ReadEntry] = []
        for entry in archive where entry.type == .file {
            var data = Data()
            _ = try archive.extract(entry, bufferSize: Self.bufferSize) { chunk in
                data.append(chunk)
            }
            result.append(ReadEntry(path: entry.path, isCompressed: entry.isCompressed, data: data))
        }
        return result
    }

    /// Writes `entries` to `destinationURL` atomically via a `.part` staging file.
    /// `onProgress(entryIndex, entryCount, path, fraction)` returns `false` to abort.
    public func write(
        entries: [Entry],
        to destinationURL: URL,
        onProgress: (_ entryIndex: Int, _ entryCount: Int, _ path: String, _ fraction: Float) -> Bool = { _, _, _, _ in true }
    ) throws {
        let fm = FileManager.default
        let parent = destinationURL.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)

        let partURL = destinationURL.appendingPathExtension("part")
        if fm.fileExists(atPath: partURL.path) {
            try? fm.removeItem(at: partURL)
        }

        do {
            try writeArchiveSynchronously(entries: entries, to: partURL, onProgress: onProgress)
            if fm.fileExists(atPath: destinationURL.path) {
                _ = try fm.replaceItemAt(destinationURL, withItemAt: partURL)
            } else {
                try fm.moveItem(at: partURL, to: destinationURL)
            }
        } catch {
            try? fm.removeItem(at: partURL)
            throw error
        }
    }

    private func writeArchiveSynchronously(
        entries: [Entry],
        to archiveURL: URL,
        onProgress: (_ entryIndex: Int, _ entryCount: Int, _ path: String, _ fraction: Float) -> Bool
    ) throws {
        let archive = try Archive(url: archiveURL, accessMode: .create)
        let count = entries.count

        for (index, entry) in entries.enumerated() {
            if !onProgress(index, count, entry.path, 0) {
                throw SongBundleWriterError.aborted
            }

            switch entry {
            case .text(let path, let content):
                let payload = Data(content.utf8)
                try writeDataEntry(
                    payload,
                    path: path,
                    stored: false,
                    into: archive,
                    index: index,
                    count: count,
                    onProgress: onProgress
                )
            case .data(let path, let data, let stored):
                try writeDataEntry(
                    data,
                    path: path,
                    stored: stored,
                    into: archive,
                    index: index,
                    count: count,
                    onProgress: onProgress
                )
            case .file(let path, let fileURL, let stored):
                try writeFileEntry(
                    fileURL,
                    path: path,
                    stored: stored,
                    into: archive,
                    index: index,
                    count: count,
                    onProgress: onProgress
                )
            }
        }

        if !onProgress(count, count, "", 1.0) {
            throw SongBundleWriterError.aborted
        }
    }

    private func writeDataEntry(
        _ data: Data,
        path: String,
        stored: Bool,
        into archive: Archive,
        index: Int,
        count: Int,
        onProgress: (_ entryIndex: Int, _ entryCount: Int, _ path: String, _ fraction: Float) -> Bool
    ) throws {
        let total = data.count
        let method: CompressionMethod = stored ? .none : .deflate
        try archive.addEntry(
            with: path,
            type: .file,
            uncompressedSize: Int64(total),
            compressionMethod: method,
            bufferSize: Self.bufferSize
        ) { position, size in
            let start = Int(position)
            guard start < total else { return Data() }
            let end = min(start + size, total)
            let fraction = total > 0 ? Float(end) / Float(total) : 1.0
            if !onProgress(index, count, path, fraction) {
                throw SongBundleWriterError.aborted
            }
            return data.subdata(in: start..<end)
        }
        if total == 0 && !onProgress(index, count, path, 1.0) {
            throw SongBundleWriterError.aborted
        }
    }

    private func writeFileEntry(
        _ fileURL: URL,
        path: String,
        stored: Bool,
        into archive: Archive,
        index: Int,
        count: Int,
        onProgress: (_ entryIndex: Int, _ entryCount: Int, _ path: String, _ fraction: Float) -> Bool
    ) throws {
        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let totalSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        let method: CompressionMethod = stored ? .none : .deflate
        try archive.addEntry(
            with: path,
            type: .file,
            uncompressedSize: totalSize,
            compressionMethod: method,
            bufferSize: Self.bufferSize
        ) { position, size in
            guard position < totalSize else { return Data() }
            try handle.seek(toOffset: UInt64(position))
            let chunk = try handle.read(upToCount: size) ?? Data()
            let done = position + Int64(chunk.count)
            let fraction = totalSize > 0 ? Float(done) / Float(totalSize) : 1.0
            if !onProgress(index, count, path, fraction) {
                throw SongBundleWriterError.aborted
            }
            return chunk
        }
        if totalSize == 0 && !onProgress(index, count, path, 1.0) {
            throw SongBundleWriterError.aborted
        }
    }

    // MARK: - Canonical Filenames

    public static func bundleFileName(songName: String, atMillis: Int64, extension ext: String = "songpad") -> String {
        let safe = sanitizeFileName(songName, fallback: "Song")
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let stamp = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(atMillis) / 1000.0))
        let trimmedExt = ext.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let resolvedExt = trimmedExt.isEmpty ? "songpad" : trimmedExt
        return "Export_\(safe)_\(stamp).\(resolvedExt)"
    }

    public static func lyricsFileName(songName: String) -> String {
        let safe = sanitizeFileName(songName, fallback: "Song")
        return "\(safe)_Lyrics.txt"
    }

    public static func singleTakeFileName(songName: String, takeName: String, extension ext: String) -> String {
        let safeSong = sanitizeFileName(songName, fallback: "Song")
        let safeTake = sanitizeFileName(takeName, fallback: "Take")
        let trimmedExt = ext.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let resolvedExt = trimmedExt.isEmpty ? "wav" : trimmedExt
        return "\(safeSong) - \(safeTake).\(resolvedExt)"
    }

    public static func safeEntryName(_ name: String) -> String {
        let sanitized = sanitizeCharacters(name).trimmingCharacters(in: .whitespacesAndNewlines)
        let clipped = String(sanitized.prefix(80))
        return clipped.isEmpty ? "untitled" : clipped
    }

    private static func sanitizeFileName(_ name: String, fallback: String) -> String {
        let replaced = sanitizeCharacters(name.trimmingCharacters(in: .whitespacesAndNewlines))
        let collapsed = replaced
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        let clipped = String(collapsed.prefix(60))
        return clipped.isEmpty ? fallback : clipped
    }

    private static func sanitizeCharacters(_ value: String) -> String {
        let forbidden: Set<Character> = ["\\", "/", ":", "*", "?", "\"", "<", ">", "|"]
        var out = String()
        out.reserveCapacity(value.count)
        for ch in value {
            if forbidden.contains(ch) || ch.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
                out.append("_")
            } else {
                out.append(ch)
            }
        }
        return out
    }
}
