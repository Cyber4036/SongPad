import Foundation

public struct SectionDraft: Sendable, Equatable, Hashable, Codable {
    public let sectionId: String
    public let bodyText: String
    public let updatedAtMillis: Int64

    public init(sectionId: String, bodyText: String, updatedAtMillis: Int64) {
        self.sectionId = sectionId
        self.bodyText = bodyText
        self.updatedAtMillis = updatedAtMillis
    }
}

public protocol LyricsDraftStore: Sendable {
    var draftsStream: AsyncStream<[String: SectionDraft]> { get }
    var currentDrafts: [String: SectionDraft] { get }

    func putDraft(sectionId: String, bodyText: String, updatedAtMillis: Int64)
    func getDraft(sectionId: String) -> SectionDraft?
    func removeDraft(sectionId: String)
    func removeDrafts(_ sectionIds: any Sequence<String>)
    func clear()
}

public final class InMemoryLyricsDraftStore: LyricsDraftStore, @unchecked Sendable {
    private let channel: CurrentValueChannel<[String: SectionDraft]>

    public init(initial: [String: SectionDraft] = [:]) {
        self.channel = CurrentValueChannel(initial)
    }

    public var draftsStream: AsyncStream<[String: SectionDraft]> { channel.stream() }
    public var currentDrafts: [String: SectionDraft] { channel.value }

    public func putDraft(sectionId: String, bodyText: String, updatedAtMillis: Int64) {
        channel.update { current in
            var next = current
            next[sectionId] = SectionDraft(sectionId: sectionId, bodyText: bodyText, updatedAtMillis: updatedAtMillis)
            return next
        }
    }

    public func getDraft(sectionId: String) -> SectionDraft? {
        channel.value[sectionId]
    }

    public func removeDraft(sectionId: String) {
        channel.update { current in
            var next = current
            next.removeValue(forKey: sectionId)
            return next
        }
    }

    public func removeDrafts(_ sectionIds: any Sequence<String>) {
        let toRemove = Set(sectionIds)
        guard !toRemove.isEmpty else { return }
        channel.update { current in
            var next = current
            for id in toRemove {
                next.removeValue(forKey: id)
            }
            return next
        }
    }

    public func clear() {
        channel.value = [:]
    }
}

/// Disk-backed `LyricsDraftStore` that atomically persists every keystroke draft to
/// `<rootDir>/lyrics_drafts.bin` using big-endian magic `0x53504452` ("SPDR").
public final class FileLyricsDraftStore: LyricsDraftStore, @unchecked Sendable {
    private static let fileName = "lyrics_drafts.bin"
    private static let magicHeader: UInt32 = 0x5350_4452 // "SPDR"
    private static let maxDrafts = 10_000
    private static let maxTextBytes = 2 * 1024 * 1024

    private let lock = NSLock()
    private let rootDir: URL
    private let fileURL: URL
    private let tmpFileURL: URL
    private let channel: CurrentValueChannel<[String: SectionDraft]>

    public init(rootDir: URL) {
        self.rootDir = rootDir
        self.fileURL = rootDir.appendingPathComponent(Self.fileName, isDirectory: false)
        self.tmpFileURL = rootDir.appendingPathComponent("\(Self.fileName).tmp", isDirectory: false)
        let loaded = Self.readFromDisk(fileURL: fileURL, tmpFileURL: tmpFileURL)
        self.channel = CurrentValueChannel(loaded)
    }

    public var draftsStream: AsyncStream<[String: SectionDraft]> { channel.stream() }
    public var currentDrafts: [String: SectionDraft] { channel.value }

    public func putDraft(sectionId: String, bodyText: String, updatedAtMillis: Int64) {
        lock.lock()
        let next = channel.update { current in
            var copy = current
            copy[sectionId] = SectionDraft(sectionId: sectionId, bodyText: bodyText, updatedAtMillis: updatedAtMillis)
            return copy
        }
        writeToDiskLocked(next)
        lock.unlock()
    }

    public func getDraft(sectionId: String) -> SectionDraft? {
        channel.value[sectionId]
    }

    public func removeDraft(sectionId: String) {
        lock.lock()
        if channel.value[sectionId] == nil {
            lock.unlock()
            return
        }
        let next = channel.update { current in
            var copy = current
            copy.removeValue(forKey: sectionId)
            return copy
        }
        writeToDiskLocked(next)
        lock.unlock()
    }

    public func removeDrafts(_ sectionIds: any Sequence<String>) {
        let toRemove = Set(sectionIds)
        guard !toRemove.isEmpty else { return }
        lock.lock()
        let existingKeys = Set(channel.value.keys)
        if existingKeys.isDisjoint(with: toRemove) {
            lock.unlock()
            return
        }
        let next = channel.update { current in
            var copy = current
            for id in toRemove {
                copy.removeValue(forKey: id)
            }
            return copy
        }
        writeToDiskLocked(next)
        lock.unlock()
    }

    public func clear() {
        lock.lock()
        channel.value = [:]
        let fm = FileManager.default
        try? fm.removeItem(at: tmpFileURL)
        try? fm.removeItem(at: fileURL)
        lock.unlock()
    }

    private static func readFromDisk(fileURL: URL, tmpFileURL: URL) -> [String: SectionDraft] {
        let fm = FileManager.default
        let sourceURL: URL
        if fm.fileExists(atPath: fileURL.path) {
            sourceURL = fileURL
        } else if fm.fileExists(atPath: tmpFileURL.path) {
            sourceURL = tmpFileURL
        } else {
            return [:]
        }

        guard let data = try? Data(contentsOf: sourceURL) else { return [:] }
        var reader = BigEndianReader(data: data)
        guard let magic = reader.readUInt32(), magic == magicHeader,
              let rawCount = reader.readInt32() else {
            return [:]
        }
        let count = min(max(Int(rawCount), 0), maxDrafts)
        var result: [String: SectionDraft] = [:]
        result.reserveCapacity(count)

        for _ in 0..<count {
            guard let sectionId = reader.readUTF(),
                  let updatedAt = reader.readInt64(),
                  let rawBytesLen = reader.readInt32() else {
                return [:]
            }
            let bytesLen = min(max(Int(rawBytesLen), 0), maxTextBytes)
            guard let bodyData = reader.readData(count: bytesLen),
                  let bodyText = String(data: bodyData, encoding: .utf8) else {
                return [:]
            }
            result[sectionId] = SectionDraft(
                sectionId: sectionId,
                bodyText: bodyText,
                updatedAtMillis: updatedAt
            )
        }
        return result
    }

    private func writeToDiskLocked(_ map: [String: SectionDraft]) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: rootDir.path) {
            try? fm.createDirectory(at: rootDir, withIntermediateDirectories: true)
        }
        if map.isEmpty {
            try? fm.removeItem(at: tmpFileURL)
            try? fm.removeItem(at: fileURL)
            return
        }

        var writer = BigEndianWriter()
        writer.writeUInt32(Self.magicHeader)
        writer.writeInt32(Int32(map.count))
        for draft in map.values {
            writer.writeUTF(draft.sectionId)
            writer.writeInt64(draft.updatedAtMillis)
            let bodyBytes = Data(draft.bodyText.utf8)
            writer.writeInt32(Int32(bodyBytes.count))
            writer.writeData(bodyBytes)
        }

        do {
            try writer.data.write(to: tmpFileURL, options: .atomic)
            if fm.fileExists(atPath: fileURL.path) {
                _ = try fm.replaceItemAt(fileURL, withItemAt: tmpFileURL)
            } else {
                try fm.moveItem(at: tmpFileURL, to: fileURL)
            }
        } catch {
            // Fallback copy if replace/move failed
            try? writer.data.write(to: fileURL, options: .atomic)
            try? fm.removeItem(at: tmpFileURL)
        }
    }
}

private struct BigEndianReader {
    private let bytes: [UInt8]
    private var offset: Int = 0

    init(data: Data) {
        self.bytes = [UInt8](data)
    }

    mutating func readUInt16() -> UInt16? {
        guard offset + 2 <= bytes.count else { return nil }
        let val = (UInt16(bytes[offset]) << 8) | UInt16(bytes[offset + 1])
        offset += 2
        return val
    }

    mutating func readUInt32() -> UInt32? {
        guard offset + 4 <= bytes.count else { return nil }
        let val = (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
        offset += 4
        return val
    }

    mutating func readInt32() -> Int32? {
        readUInt32().map { Int32(bitPattern: $0) }
    }

    mutating func readInt64() -> Int64? {
        guard offset + 8 <= bytes.count else { return nil }
        var raw: UInt64 = 0
        for i in 0..<8 {
            raw = (raw << 8) | UInt64(bytes[offset + i])
        }
        offset += 8
        return Int64(bitPattern: raw)
    }

    mutating func readData(count: Int) -> Data? {
        guard count >= 0, offset + count <= bytes.count else { return nil }
        let slice = Data(bytes[offset..<(offset + count)])
        offset += count
        return slice
    }

    mutating func readUTF() -> String? {
        guard let len = readUInt16(),
              let utfData = readData(count: Int(len)) else {
            return nil
        }
        return String(data: utfData, encoding: .utf8)
    }
}

private struct BigEndianWriter {
    var data = Data()

    mutating func writeUInt16(_ value: UInt16) {
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8(value & 0xFF))
    }

    mutating func writeUInt32(_ value: UInt32) {
        data.append(UInt8((value >> 24) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8(value & 0xFF))
    }

    mutating func writeInt32(_ value: Int32) {
        writeUInt32(UInt32(bitPattern: value))
    }

    mutating func writeInt64(_ value: Int64) {
        let raw = UInt64(bitPattern: value)
        for shift in stride(from: 56, through: 0, by: -8) {
            data.append(UInt8((raw >> shift) & 0xFF))
        }
    }

    mutating func writeData(_ chunk: Data) {
        data.append(chunk)
    }

    mutating func writeUTF(_ string: String) {
        let utf8 = Data(string.utf8)
        let length = min(utf8.count, Int(UInt16.max))
        writeUInt16(UInt16(length))
        data.append(utf8.prefix(length))
    }
}

public extension LyricsDocument {
    func withDrafts(_ drafts: [String: SectionDraft]) -> LyricsDocument {
        guard !drafts.isEmpty, !sections.isEmpty else { return self }
        var changed = false
        var latestUpdate = meta.updatedAt
        let mergedSections = sections.map { sec -> Section in
            if let draft = drafts[sec.id], draft.bodyText != sec.bodyText {
                changed = true
                let ts = max(sec.meta.updatedAt, draft.updatedAtMillis)
                if ts > latestUpdate { latestUpdate = ts }
                var updated = sec
                updated.bodyText = draft.bodyText
                updated.meta.updatedAt = ts
                return updated
            }
            return sec
        }
        guard changed else { return self }
        var copy = self
        copy.sections = mergedSections
        copy.meta.updatedAt = latestUpdate
        return copy
    }
}
