import Foundation
import Observation
import SongPadModel

@MainActor
@Observable
public final class SearchStore {
    public static let defaultDebounceMs: UInt64 = 200
    /// FTS5 prefix indexes start at 2 characters (`prefix='2 3 4'`); a single letter would scan.
    public static let minQueryLength: Int = 2

    @ObservationIgnored private let engine: any SearchEngine
    @ObservationIgnored private let debounceMs: UInt64
    @ObservationIgnored private let taskBox = SearchTaskBox()

    public private(set) var query: String = ""
    public private(set) var filter: SearchFilter = .all
    public private(set) var state: SearchState = .idle(query: "")
    public private(set) var songScope: String?

    @ObservationIgnored private var lastEvaluatedKey: SearchKey?

    public init(
        engine: any SearchEngine,
        debounceMs: UInt64 = SearchStore.defaultDebounceMs
    ) {
        self.engine = engine
        self.debounceMs = debounceMs
    }

    deinit {
        taskBox.cancel()
    }

    /// Binding property for SwiftUI `TextField` / `PillSearchBar`.
    public var queryText: String {
        get { query }
        set { setQuery(newValue) }
    }

    /// Set once by the screen: `nil` for global search, a song id for "search in song".
    public func bind(songId: String?) {
        guard songScope != songId else { return }
        songScope = songId
        scheduleSearch()
    }

    public func setQuery(_ q: String) {
        guard query != q else { return }
        query = q
        scheduleSearch()
    }

    public func clear() {
        setQuery("")
    }

    public func setFilter(_ f: SearchFilter) {
        guard filter != f else { return }
        filter = f
    }

    private func scheduleSearch() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = SearchKey(query: trimmed, songScope: songScope)
        if key == lastEvaluatedKey {
            return
        }
        lastEvaluatedKey = key
        taskBox.cancel()

        if trimmed.isEmpty {
            let next: SearchState = .idle(query: "")
            if state != next {
                state = next
            }
            return
        }

        let debounceNs = debounceMs * 1_000_000
        let engine = self.engine
        let task = Task { [weak self] in
            if debounceNs > 0 {
                try? await Task.sleep(nanoseconds: debounceNs)
            }
            guard !Task.isCancelled, let self else { return }

            if trimmed.count < Self.minQueryLength {
                let next: SearchState = .idle(query: trimmed)
                if self.state != next {
                    self.state = next
                }
                return
            }

            let searchingState: SearchState = .searching(query: trimmed)
            if self.state != searchingState {
                self.state = searchingState
            }

            let stream: AsyncStream<SearchResults> = if let scope = key.songScope {
                engine.searchInSong(songId: scope, query: trimmed)
            } else {
                engine.searchGlobal(query: trimmed)
            }

            for await results in stream {
                guard !Task.isCancelled else { return }
                let next: SearchState = results.isEmpty
                    ? .noResults(query: trimmed)
                    : .results(query: trimmed, results: results)
                if self.state != next {
                    self.state = next
                }
            }
        }
        taskBox.set(task)
    }

    private struct SearchKey: Equatable {
        let query: String
        let songScope: String?
    }
}

private final class SearchTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<Void, Never>?

    func set(_ newTask: Task<Void, Never>) {
        lock.lock()
        let previous = task
        task = newTask
        lock.unlock()
        previous?.cancel()
    }

    func cancel() {
        lock.lock()
        let previous = task
        task = nil
        lock.unlock()
        previous?.cancel()
    }
}
