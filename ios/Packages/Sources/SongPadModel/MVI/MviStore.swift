import Foundation

/// Minimal serial MVI loop (used by the Capture screen). Intents are queued and reduced
/// sequentially in order so state-machine transitions stay strictly serialized.
public final class MviStore<State: Sendable, Intent: Sendable, Effect: Sendable>: @unchecked Sendable {
    private enum QueueItem: Sendable {
        case intent(Intent)
        case barrier(CheckedContinuation<Void, Never>)
    }

    private struct StreamBox: @unchecked Sendable {
        let stream: AsyncStream<QueueItem>
    }

    private final class TaskBox: @unchecked Sendable {
        private let lock = NSLock()
        private var task: Task<Void, Never>?

        func set(_ task: Task<Void, Never>) {
            lock.lock()
            self.task = task
            lock.unlock()
        }

        func cancel() {
            lock.lock()
            let t = task
            task = nil
            lock.unlock()
            t?.cancel()
        }
    }

    private let stateChannel: CurrentValueChannel<State>
    private let effectChannel: PassthroughChannel<Effect>
    private let queueContinuation: AsyncStream<QueueItem>.Continuation
    private let taskBox: TaskBox

    public var stateStream: AsyncStream<State> { stateChannel.stream() }
    public var effectsStream: AsyncStream<Effect> { effectChannel.stream() }
    public var current: State { stateChannel.value }

    public init(
        initialState: State,
        handler: @escaping @Sendable (MviStore<State, Intent, Effect>, Intent) async -> Void
    ) {
        let (stream, continuation) = AsyncStream.makeStream(of: QueueItem.self, bufferingPolicy: .unbounded)
        let box = StreamBox(stream: stream)
        self.stateChannel = CurrentValueChannel(initialState)
        self.effectChannel = PassthroughChannel<Effect>(bufferingPolicy: .bufferingNewest(16))
        self.queueContinuation = continuation
        self.taskBox = TaskBox()

        self.taskBox.set(Task { [weak self] in
            for await item in box.stream {
                switch item {
                case .intent(let intent):
                    guard let self else { return }
                    await handler(self, intent)
                case .barrier(let cont):
                    cont.resume()
                }
            }
        })
    }

    deinit {
        queueContinuation.finish()
        taskBox.cancel()
    }

    public func dispatch(_ intent: Intent) {
        queueContinuation.yield(.intent(intent))
    }

    /// Suspends until all previously dispatched intents have completed processing.
    public func flush() async {
        await withCheckedContinuation { continuation in
            let result = queueContinuation.yield(.barrier(continuation))
            if case .terminated = result {
                continuation.resume()
            }
        }
    }

    public func reduce(_ transform: (State) -> State) {
        stateChannel.update(transform)
    }

    public func emit(_ effect: Effect) {
        effectChannel.send(effect)
    }
}
