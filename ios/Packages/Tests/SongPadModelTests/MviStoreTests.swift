import XCTest
@testable import SongPadModel

private final class EffectsCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func append(_ value: String) {
        lock.lock()
        items.append(value)
        lock.unlock()
    }
    var values: [String] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }
}

final class MviStoreTests: XCTestCase {
    private enum Intent: Sendable {
        case inc
        case add(Int)
    }

    func testIntentsAreReducedInOrderAndEffectsDelivered() async {
        let collector = EffectsCollector()
        let store = MviStore<Int, Intent, String>(initialState: 0) { store, intent in
            switch intent {
            case .inc:
                store.reduce { $0 + 1 }
            case .add(let n):
                store.reduce { $0 + n }
                store.emit("added \(n)")
            }
        }

        let listener = Task {
            for await effect in store.effectsStream {
                collector.append(effect)
            }
        }

        // Yield once so the listener registers before dispatching.
        await Task.yield()

        store.dispatch(.inc)
        store.dispatch(.add(10))
        store.dispatch(.inc)
        await store.flush()
        await Task.yield()

        XCTAssertEqual(store.current, 12)
        XCTAssertEqual(collector.values, ["added 10"])
        listener.cancel()
    }
}
