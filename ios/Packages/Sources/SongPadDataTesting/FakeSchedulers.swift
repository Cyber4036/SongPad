import Foundation
import SongPadModel

public final class FakeTranscodeScheduler: TranscodeScheduler, @unchecked Sendable {
    private let lock = NSLock()
    private var _enqueued: [String] = []

    public init() {}

    public var enqueued: [String] {
        lock.lock(); defer { lock.unlock() }; return _enqueued
    }

    public func enqueue(takeId: String) {
        lock.lock()
        _enqueued.append(takeId)
        lock.unlock()
    }
}

public final class FakeStorageProbe: StorageProbe, @unchecked Sendable {
    private let lock = NSLock()
    private var _freeBytes: Int64

    public init(freeBytes: Int64 = 10 * 1024 * 1024 * 1024) {
        self._freeBytes = freeBytes
    }

    public var freeBytesValue: Int64 {
        get { lock.lock(); defer { lock.unlock() }; return _freeBytes }
        set { lock.lock(); _freeBytes = newValue; lock.unlock() }
    }

    public func freeBytes() -> Int64 {
        freeBytesValue
    }
}
