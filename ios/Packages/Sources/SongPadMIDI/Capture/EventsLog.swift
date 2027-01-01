import Foundation
import SongPadModel

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Crash-safe MIDI log: `takes/{takeId}/events.log` with 12-byte big-endian records
/// (`frameIndex:Int64 · note:UInt8 · velocity:UInt8 · on:UInt8 · pad:UInt8`).
public final class EventsLog: @unchecked Sendable {
    public static let recordBytes = 12

    private let lock = NSLock()
    private let fileURL: URL
    private var fileHandle: FileHandle?
    private var pendingBuffer = Data()
    private var pendingSinceSync = 0

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func open() {
        lock.lock()
        defer { lock.unlock() }
        let fm = FileManager.default
        let parent = fileURL.deletingLastPathComponent()
        try? fm.createDirectory(at: parent, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: fileURL.path) {
            fm.createFile(atPath: fileURL.path, contents: nil)
        }
        if let handle = try? FileHandle(forUpdating: fileURL) {
            _ = try? handle.seekToEnd()
            fileHandle = handle
        }
    }

    public func append(_ event: MidiEvent) {
        lock.lock()
        defer { lock.unlock() }
        guard fileHandle != nil else { return }

        let rawFrame = UInt64(bitPattern: event.frameIndex)
        var record = Data(capacity: Self.recordBytes)
        for shift in stride(from: 56, through: 0, by: -8) {
            record.append(UInt8((rawFrame >> shift) & 0xFF))
        }
        record.append(UInt8(clamping: event.note))
        record.append(UInt8(clamping: event.velocity))
        record.append(event.isNoteOn ? 1 : 0)
        record.append(0)

        pendingBuffer.append(record)
        pendingSinceSync += 1

        if pendingBuffer.count >= 4096 {
            flushBufferLocked()
        }
    }

    /// Flush buffered bytes and `fsync` to disk; called on writer cadence, never on touch path.
    public func sync() {
        lock.lock()
        defer { lock.unlock() }
        guard let handle = fileHandle, pendingSinceSync > 0 else { return }
        flushBufferLocked()
        _ = fsync(handle.fileDescriptor)
        pendingSinceSync = 0
    }

    public func close() {
        lock.lock()
        defer { lock.unlock() }
        if let handle = fileHandle {
            if pendingSinceSync > 0 || !pendingBuffer.isEmpty {
                flushBufferLocked()
                _ = fsync(handle.fileDescriptor)
                pendingSinceSync = 0
            }
            try? handle.close()
        }
        fileHandle = nil
        pendingBuffer.removeAll(keepingCapacity: false)
    }

    @discardableResult
    public func delete() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let handle = fileHandle {
            try? handle.close()
            fileHandle = nil
        }
        pendingBuffer.removeAll(keepingCapacity: false)
        pendingSinceSync = 0
        do {
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try FileManager.default.removeItem(at: fileURL)
            }
            return true
        } catch {
            return false
        }
    }

    private func flushBufferLocked() {
        guard let handle = fileHandle, !pendingBuffer.isEmpty else { return }
        try? handle.write(contentsOf: pendingBuffer)
        pendingBuffer.removeAll(keepingCapacity: true)
    }

    /// Reads whole 12-byte records, ignoring any trailing partial record, optionally truncated to `maxFrameExclusive`.
    public static func read(fileURL: URL, maxFrameExclusive: Int64 = .max) -> [MidiEvent] {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL) else {
            return []
        }
        let bytes = [UInt8](data)
        let n = bytes.count / recordBytes
        var events: [MidiEvent] = []
        events.reserveCapacity(n)

        for idx in 0..<n {
            let off = idx * recordBytes
            var rawFrame: UInt64 = 0
            for b in 0..<8 {
                rawFrame = (rawFrame << 8) | UInt64(bytes[off + b])
            }
            let frame = Int64(bitPattern: rawFrame)
            let note = Int(bytes[off + 8])
            let vel = Int(bytes[off + 9])
            let on = bytes[off + 10] != 0
            if frame >= 0 && frame < maxFrameExclusive && note <= 127 && vel <= 127 {
                events.append(MidiEvent(frameIndex: frame, note: note, velocity: vel, isNoteOn: on))
            }
        }
        return closeDangling(events, endFrame: maxFrameExclusive)
    }

    /// Notes still held at the truncation point receive a Note-Off so the SMF is well-formed.
    public static func closeDangling(_ events: [MidiEvent], endFrame: Int64) -> [MidiEvent] {
        var heldOrder: [Int] = []
        var heldSet = Set<Int>()
        for e in events {
            if e.isNoteOn {
                if heldSet.insert(e.note).inserted {
                    heldOrder.append(e.note)
                }
            } else {
                if heldSet.remove(e.note) != nil {
                    heldOrder.removeAll { $0 == e.note }
                }
            }
        }
        guard !heldOrder.isEmpty else { return events }
        let maxEventFrame = events.map(\.frameIndex).max() ?? 0
        let last: Int64
        if endFrame == .max {
            last = maxEventFrame + 1
        } else {
            last = max(endFrame - 1, maxEventFrame)
        }
        let clampedLast = max(last, 0)
        return events + heldOrder.map { MidiEvent(frameIndex: clampedLast, note: $0, velocity: 0, isNoteOn: false) }
    }
}
