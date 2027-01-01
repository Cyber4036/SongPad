import Foundation
import SongPadModel

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// `MidiCaptureEngine` implementation: timestamps key events onto the audio frame timeline,
/// streams them to `events.log`, and serializes SMF Type 0 (`performance.mid`) on commit.
public final class MidiCaptureEngineImpl: MidiCaptureEngine, @unchecked Sendable {
    private let lock = NSLock()
    private let recorder: any AudioRecorderEngine
    private let files: any TakeFileStore
    private let ids: any IdGenerator

    private var events: [MidiEvent] = []
    private var log: EventsLog?
    private var activeTakeId: String?

    public init(
        recorder: any AudioRecorderEngine,
        files: any TakeFileStore,
        ids: any IdGenerator
    ) {
        self.recorder = recorder
        self.files = files
        self.ids = ids
    }

    /// Binds `events.log` to the take directory. Idempotent if already active for `takeId`.
    public func beginTake(_ takeId: String) {
        lock.lock()
        defer { lock.unlock() }
        if activeTakeId == takeId && log != nil { return }
        resetLocked()
        activeTakeId = takeId
        let newLog = EventsLog(fileURL: files.fileURL(for: TakePaths.eventsLog(takeId)))
        newLog.open()
        log = newLog
    }

    public func onKeyDown(note: Int, velocity: Int, eventTimeNanos: Int64) {
        let frame = recorder.frameIndexFor(eventTimeNanos: eventTimeNanos)
        let event = MidiEvent(
            frameIndex: frame,
            note: min(max(note, 0), 127),
            velocity: min(max(velocity, 1), 127),
            isNoteOn: true
        )
        lock.lock()
        events.append(event)
        let activeLog = log
        lock.unlock()
        activeLog?.append(event)
    }

    public func onKeyUp(note: Int, eventTimeNanos: Int64) {
        let frame = recorder.frameIndexFor(eventTimeNanos: eventTimeNanos)
        let event = MidiEvent(
            frameIndex: frame,
            note: min(max(note, 0), 127),
            velocity: 0,
            isNoteOn: false
        )
        lock.lock()
        events.append(event)
        let activeLog = log
        lock.unlock()
        activeLog?.append(event)
    }

    /// ~1 s cadence, invoked from the recorder's writer thread — never the touch path.
    public func flushLog() {
        lock.lock()
        let activeLog = log
        lock.unlock()
        activeLog?.sync()
    }

    public func commit(takeId: String) async -> Result<MidiAsset?, DomainException> {
        let snapshot: [MidiEvent]
        let currentLog: EventsLog?
        lock.lock()
        snapshot = events
        currentLog = log
        log = nil
        activeTakeId = nil
        events.removeAll(keepingCapacity: false)
        lock.unlock()

        currentLog?.close()
        if snapshot.isEmpty {
            _ = currentLog?.delete()
            return .success(nil)
        }

        do {
            try Task.checkCancellation()
            let closed = EventsLog.closeDangling(snapshot, endFrame: .max)
            let asset = try writeMidi(takeId: takeId, events: closed)
            _ = currentLog?.delete()
            return .success(asset)
        } catch is CancellationError {
            return domainFailure(MidiError.io(detail: "cancelled"))
        } catch {
            return domainFailure(MidiError.io(detail: error.localizedDescription))
        }
    }

    public func reset() {
        lock.lock()
        resetLocked()
        lock.unlock()
    }

    /// Converts a surviving `events.log` to `performance.mid`, truncated to `frameCount`.
    public func recover(takeId: String, frameCount: Int64) -> MidiAsset? {
        let logURL = files.fileURL(for: TakePaths.eventsLog(takeId))
        let recovered = EventsLog.read(fileURL: logURL, maxFrameExclusive: frameCount)
        let asset: MidiAsset?
        if recovered.isEmpty {
            asset = nil
        } else {
            asset = try? writeMidi(takeId: takeId, events: recovered)
        }
        try? FileManager.default.removeItem(at: logURL)
        return asset
    }

    private func resetLocked() {
        events.removeAll(keepingCapacity: false)
        log?.close()
        _ = log?.delete()
        log = nil
        activeTakeId = nil
    }

    private func writeMidi(takeId: String, events: [MidiEvent]) throws -> MidiAsset {
        let bytes = SmfWriter.write(events)
        let relativePath = TakePaths.midi(takeId)
        let targetURL = files.fileURL(for: relativePath)
        let parentURL = targetURL.deletingLastPathComponent()
        let fm = FileManager.default
        try fm.createDirectory(at: parentURL, withIntermediateDirectories: true)

        let tmpURL = URL(fileURLWithPath: targetURL.path + ".tmp")
        try bytes.write(to: tmpURL)
        if let handle = try? FileHandle(forReadingFrom: tmpURL) {
            _ = fsync(handle.fileDescriptor)
            try? handle.close()
        }
        if fm.fileExists(atPath: targetURL.path) {
            _ = try fm.replaceItemAt(targetURL, withItemAt: tmpURL)
        } else {
            try fm.moveItem(at: tmpURL, to: targetURL)
        }

        return MidiAsset(
            id: ids.newId(),
            takeId: takeId,
            relativePath: relativePath,
            ppq: MidiTiming.ppq,
            byteSize: Int64(bytes.count),
            eventCount: events.count
        )
    }
}
