import Foundation
import SongPadModel

public final class FakePianoSamplerEngine: PianoSamplerEngine, @unchecked Sendable {
    private let lock = NSLock()
    private let _loaded = CurrentValueChannel<Bool>(false)

    private var _loadAsyncCallCount = 0
    private var _armCallCount = 0
    private var _disarmCallCount = 0
    private var _releaseCallCount = 0
    private var _armResult: Result<Void, DomainException> = .success(())
    private var _lastArmedMode: TakeType?
    private var _noteOnCalls: [(note: Int, velocity: Int)] = []
    private var _noteOffCalls: [Int] = []

    public init() {}

    public var loadedStream: AsyncStream<Bool> { _loaded.stream() }
    public var isLoaded: Bool { _loaded.value }

    public var loadAsyncCallCount: Int { lock.lock(); defer { lock.unlock() }; return _loadAsyncCallCount }
    public var armCallCount: Int { lock.lock(); defer { lock.unlock() }; return _armCallCount }
    public var disarmCallCount: Int { lock.lock(); defer { lock.unlock() }; return _disarmCallCount }
    public var releaseCallCount: Int { lock.lock(); defer { lock.unlock() }; return _releaseCallCount }
    public var armResult: Result<Void, DomainException> {
        get { lock.lock(); defer { lock.unlock() }; return _armResult }
        set { lock.lock(); _armResult = newValue; lock.unlock() }
    }
    public var lastArmedMode: TakeType? { lock.lock(); defer { lock.unlock() }; return _lastArmedMode }
    public var noteOnCalls: [(note: Int, velocity: Int)] { lock.lock(); defer { lock.unlock() }; return _noteOnCalls }
    public var noteOffCalls: [Int] { lock.lock(); defer { lock.unlock() }; return _noteOffCalls }

    public func completeLoad() {
        _loaded.value = true
    }

    public func loadAsync() {
        lock.lock()
        _loadAsyncCallCount += 1
        lock.unlock()
    }

    public func arm(mode: TakeType) -> Result<Void, DomainException> {
        lock.lock()
        _armCallCount += 1
        _lastArmedMode = mode
        let result = _armResult
        lock.unlock()
        return result
    }

    public func disarm() {
        lock.lock()
        _disarmCallCount += 1
        lock.unlock()
    }

    public func noteOn(note: Int, velocity: Int) {
        lock.lock()
        _noteOnCalls.append((note, velocity))
        lock.unlock()
    }

    public func noteOff(note: Int) {
        lock.lock()
        _noteOffCalls.append(note)
        lock.unlock()
    }

    public func release() {
        lock.lock()
        _releaseCallCount += 1
        lock.unlock()
    }
}
