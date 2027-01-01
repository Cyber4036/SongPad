import Foundation
import SongPadModel

public final class FakeMidiCaptureEngine: MidiCaptureEngine, @unchecked Sendable {
    private let lock = NSLock()
    private let frameOf: @Sendable (Int64) -> Int64
    private var _events: [MidiEvent] = []
    private var _resetCount: Int = 0

    public init(frameOf: @escaping @Sendable (Int64) -> Int64 = { $0 / 20_833 }) {
        self.frameOf = frameOf
    }

    public var events: [MidiEvent] {
        lock.lock(); defer { lock.unlock() }; return _events
    }

    public var resetCount: Int {
        lock.lock(); defer { lock.unlock() }; return _resetCount
    }

    public func onKeyDown(note: Int, velocity: Int, eventTimeNanos: Int64) {
        let event = MidiEvent(frameIndex: frameOf(eventTimeNanos), note: note, velocity: velocity, isNoteOn: true)
        lock.lock()
        _events.append(event)
        lock.unlock()
    }

    public func onKeyUp(note: Int, eventTimeNanos: Int64) {
        let event = MidiEvent(frameIndex: frameOf(eventTimeNanos), note: note, velocity: 0, isNoteOn: false)
        lock.lock()
        _events.append(event)
        lock.unlock()
    }

    public func commit(takeId: String) async -> Result<MidiAsset?, DomainException> {
        lock.lock()
        let count = _events.count
        _events.removeAll()
        lock.unlock()
        if count == 0 { return .success(nil) }
        return .success(
            MidiAsset(
                id: "midi-\(takeId)",
                takeId: takeId,
                relativePath: TakePaths.midi(takeId),
                ppq: MidiTiming.ppq,
                byteSize: Int64(22 + count * 8),
                eventCount: count
            )
        )
    }

    public func reset() {
        lock.lock()
        _resetCount += 1
        _events.removeAll()
        lock.unlock()
    }
}
