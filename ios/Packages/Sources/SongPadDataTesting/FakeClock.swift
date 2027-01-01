import Foundation
import SongPadModel

public final class FakeClock: Clock, @unchecked Sendable {
    private let lock = NSLock()
    private var _now: Int64

    public init(now: Int64 = 1_700_000_000_000) {
        self._now = now
    }

    public var now: Int64 {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _now
        }
        set {
            lock.lock()
            _now = newValue
            lock.unlock()
        }
    }

    public func nowMillis() -> Int64 {
        now
    }

    public func advance(by ms: Int64) {
        lock.lock()
        _now += ms
        lock.unlock()
    }
}

public final class SequentialIdGenerator: IdGenerator, @unchecked Sendable {
    private let lock = NSLock()
    private let prefix: String
    private var counter: Int = 0

    public init(prefix: String = "id") {
        self.prefix = prefix
    }

    public func newId() -> String {
        lock.lock()
        defer { lock.unlock() }
        counter += 1
        return "\(prefix)-\(counter)"
    }
}
