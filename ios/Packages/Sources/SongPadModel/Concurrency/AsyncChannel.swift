import Foundation

/// Thread-safe, multi-subscriber current-value broadcast channel (Swift 6 `Sendable` equivalent of `StateFlow`).
public final class CurrentValueChannel<Element: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: Element
    private let bufferingPolicy: AsyncStream<Element>.Continuation.BufferingPolicy
    private var continuations: [UUID: AsyncStream<Element>.Continuation] = [:]

    public init(
        _ initialValue: Element,
        bufferingPolicy: AsyncStream<Element>.Continuation.BufferingPolicy = .unbounded
    ) {
        self._value = initialValue
        self.bufferingPolicy = bufferingPolicy
    }

    public var value: Element {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _value
        }
        set {
            let targets: [AsyncStream<Element>.Continuation]
            lock.lock()
            _value = newValue
            targets = Array(continuations.values)
            lock.unlock()
            for continuation in targets {
                continuation.yield(newValue)
            }
        }
    }

    @discardableResult
    public func update(_ transform: (Element) -> Element) -> Element {
        let nextValue: Element
        let targets: [AsyncStream<Element>.Continuation]
        lock.lock()
        nextValue = transform(_value)
        _value = nextValue
        targets = Array(continuations.values)
        lock.unlock()
        for continuation in targets {
            continuation.yield(nextValue)
        }
        return nextValue
    }

    public func stream() -> AsyncStream<Element> {
        let id = UUID()
        return AsyncStream(bufferingPolicy: bufferingPolicy) { continuation in
            let current: Element
            lock.lock()
            current = _value
            continuations[id] = continuation
            lock.unlock()
            continuation.yield(current)
            continuation.onTermination = { [weak self] _ in
                self?.removeContinuation(id)
            }
        }
    }

    private func removeContinuation(_ id: UUID) {
        lock.lock()
        continuations.removeValue(forKey: id)
        lock.unlock()
    }
}

/// Thread-safe, multi-subscriber broadcast channel (Swift 6 `Sendable` equivalent of `SharedFlow`).
public final class PassthroughChannel<Element: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private let bufferingPolicy: AsyncStream<Element>.Continuation.BufferingPolicy
    private var continuations: [UUID: AsyncStream<Element>.Continuation] = [:]

    public init(
        bufferingPolicy: AsyncStream<Element>.Continuation.BufferingPolicy = .bufferingNewest(64)
    ) {
        self.bufferingPolicy = bufferingPolicy
    }

    public func send(_ element: Element) {
        let targets: [AsyncStream<Element>.Continuation]
        lock.lock()
        targets = Array(continuations.values)
        lock.unlock()
        for continuation in targets {
            continuation.yield(element)
        }
    }

    public func stream() -> AsyncStream<Element> {
        let id = UUID()
        return AsyncStream(bufferingPolicy: bufferingPolicy) { continuation in
            lock.lock()
            continuations[id] = continuation
            lock.unlock()
            continuation.onTermination = { [weak self] _ in
                self?.removeContinuation(id)
            }
        }
    }

    private func removeContinuation(_ id: UUID) {
        lock.lock()
        continuations.removeValue(forKey: id)
        lock.unlock()
    }
}

public extension AsyncStream {
    func firstValue() async -> Element? {
        var iterator = makeAsyncIterator()
        return await iterator.next()
    }
}

/// Maps a `CurrentValueChannel` stream synchronously using a `@Sendable` transform.
public func mapChannel<A: Sendable, Output: Sendable>(
    _ channel: CurrentValueChannel<A>,
    transform: @escaping @Sendable (A) -> Output
) -> AsyncStream<Output> {
    AsyncStream { continuation in
        let task = Task {
            for await value in channel.stream() {
                if Task.isCancelled { break }
                continuation.yield(transform(value))
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in
            task.cancel()
        }
    }
}

/// Combines two `CurrentValueChannel`s into an `AsyncStream` emitting whenever either changes.
public func combineChannels<A: Sendable, B: Sendable, Output: Sendable>(
    _ a: CurrentValueChannel<A>,
    _ b: CurrentValueChannel<B>,
    transform: @escaping @Sendable (A, B) -> Output
) -> AsyncStream<Output> {
    AsyncStream { continuation in
        let lock = NSLock()
        let latestA = UnsafeMutableValueBox<A>(a.value)
        let latestB = UnsafeMutableValueBox<B>(b.value)
        let seeded = UnsafeMutableValueBox<Bool>(false)

        let emitIfReady: @Sendable () -> Void = {
            let output = lock.withLock {
                seeded.value = true
                return transform(latestA.value, latestB.value)
            }
            continuation.yield(output)
        }

        emitIfReady()

        let taskA = Task {
            var isFirst = true
            for await val in a.stream() {
                if Task.isCancelled { break }
                if isFirst {
                    isFirst = false
                    lock.withLock {
                        latestA.value = val
                    }
                    continue
                }
                let output = lock.withLock {
                    latestA.value = val
                    return transform(val, latestB.value)
                }
                continuation.yield(output)
            }
        }

        let taskB = Task {
            var isFirst = true
            for await val in b.stream() {
                if Task.isCancelled { break }
                if isFirst {
                    isFirst = false
                    lock.withLock {
                        latestB.value = val
                    }
                    continue
                }
                let output = lock.withLock {
                    latestB.value = val
                    return transform(latestA.value, val)
                }
                continuation.yield(output)
            }
        }

        continuation.onTermination = { _ in
            taskA.cancel()
            taskB.cancel()
        }
    }
}

/// Combines multiple `CurrentValueChannel` changes by listening to each and invoking `snapshot()` on change.
public func combineSnapshotStreams<Output: Sendable>(
    observing triggers: [@Sendable () -> AsyncStream<Void>],
    snapshot: @escaping @Sendable () -> Output
) -> AsyncStream<Output> {
    AsyncStream { continuation in
        continuation.yield(snapshot())
        let tasks = triggers.map { makeStream in
            Task {
                var isFirst = true
                for await _ in makeStream() {
                    if Task.isCancelled { break }
                    if isFirst {
                        isFirst = false
                        continue
                    }
                    continuation.yield(snapshot())
                }
            }
        }
        continuation.onTermination = { _ in
            for task in tasks {
                task.cancel()
            }
        }
    }
}

private final class UnsafeMutableValueBox<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) { self.value = value }
}
