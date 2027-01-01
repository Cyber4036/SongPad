import SongPadDataTesting
import SongPadModel
import XCTest
@testable import FeatureSearch

final class SearchStoreTests: XCTestCase {
    private struct TestEnv {
        let store = InMemoryStore()
        let songs: FakeSongRepository
        let lyrics: FakeLyricsRepository
        let notes: FakeNoteRepository
        let takes: FakeTakeRepository
        let engine: FakeSearchEngine

        init() {
            self.songs = FakeSongRepository(store: store)
            self.lyrics = FakeLyricsRepository(store: store)
            self.notes = FakeNoteRepository(store: store)
            self.takes = FakeTakeRepository(store: store)
            self.engine = FakeSearchEngine(store: store)
        }
    }

    @MainActor
    func testDebounceRequiresTwoCharactersGroupsResultsAndScopesToSong() async throws {
        let env = TestEnv()
        let songA = try await env.songs.create(name: "Neon Rain").get()
        let songB = try await env.songs.create(name: "Other").get()
        let secA = try await env.lyrics.insertSection(songId: songA.id, tag: .chorus, customLabel: nil, atIndex: nil).get()
        try await env.lyrics.updateSectionText(sectionId: secA.id, bodyText: "neon rain on the window").get()
        let secB = try await env.lyrics.insertSection(songId: songB.id, tag: .verse, customLabel: nil, atIndex: nil).get()
        try await env.lyrics.updateSectionText(sectionId: secB.id, bodyText: "the neon sign hums").get()
        _ = try await env.notes.create(draft: NoteDraft(songId: songA.id, bodyText: "Add neon reverb")).get()
        let draftTake = TakeDraft(
            takeId: env.store.ids.newId(),
            name: "Neon vocal",
            type: .voice,
            songId: songA.id,
            newSongName: nil,
            audio: CapturedAudio(takeId: "t1", relativePath: TakePaths.pcm("t1"), frames: 48_000, byteSize: 96_000, peaksPath: nil),
            midi: nil,
            qualityMode: .standard
        )
        _ = try await env.takes.commit(draft: draftTake).get()

        // Use real 200 ms default debounce to test debounce window faithfully.
        let searchStore = SearchStore(engine: env.engine, debounceMs: SearchStore.defaultDebounceMs)

        // Single character stays idle after debounce.
        searchStore.setQuery("n")
        try await waitUntil { searchStore.state == .idle(query: "n") }

        // Setting a >=2 char query does not resolve before the 200 ms debounce elapses.
        searchStore.setQuery("ne")
        try await Task.sleep(nanoseconds: 60_000_000)
        XCTAssertEqual(searchStore.state, .idle(query: "n"))

        // Updating query resets debounce and resolves grouped results.
        searchStore.setQuery("neon")
        try await waitUntil {
            if case .results(let q, _) = searchStore.state { return q == "neon" }
            return false
        }

        guard case .results(_, let globalResults) = searchStore.state else {
            return XCTFail("Expected .results state")
        }
        XCTAssertEqual(globalResults.songs.map(\.songId), [songA.id])
        XCTAssertEqual(Set(globalResults.lyrics.map(\.sectionId)), Set([secA.id, secB.id]))
        XCTAssertEqual(globalResults.notes.count, 1)
        XCTAssertEqual(globalResults.takes.count, 1)

        // Scoping to songB narrows results to songB's lyrics only.
        searchStore.bind(songId: songB.id)
        try await waitUntil {
            if case .results(_, let r) = searchStore.state {
                return r.songs.isEmpty && r.lyrics.map(\.sectionId) == [secB.id]
            }
            return false
        }

        // Unmatched query transitions to .noResults.
        searchStore.setQuery("zzzz")
        try await waitUntil { searchStore.state == .noResults(query: "zzzz") }

        // Clear immediately resets to .idle("").
        searchStore.clear()
        XCTAssertEqual(searchStore.state, .idle(query: ""))
    }

    @MainActor
    func testFilterTabsHaveAllFiveCategories() {
        let env = TestEnv()
        XCTAssertEqual(
            SearchFilter.allCases.map(\.label),
            ["All", "Songs", "Lyrics", "Notes", "Takes"]
        )
        let searchStore = SearchStore(engine: env.engine, debounceMs: 10)
        XCTAssertEqual(searchStore.filter, .all)
        searchStore.setFilter(.lyrics)
        XCTAssertEqual(searchStore.filter, .lyrics)
        searchStore.setFilter(.notes)
        XCTAssertEqual(searchStore.filter, .notes)
        searchStore.setFilter(.takes)
        XCTAssertEqual(searchStore.filter, .takes)
        searchStore.setFilter(.songs)
        XCTAssertEqual(searchStore.filter, .songs)
    }
}

@MainActor
private func waitUntil(
    timeoutNs: UInt64 = 2_000_000_000,
    condition: () -> Bool
) async throws {
    let start = DispatchTime.now().uptimeNanoseconds
    while !condition() {
        if DispatchTime.now().uptimeNanoseconds - start > timeoutNs {
            XCTFail("Timed out waiting for SearchStore condition")
            return
        }
        try await Task.sleep(nanoseconds: 10_000_000)
    }
}
