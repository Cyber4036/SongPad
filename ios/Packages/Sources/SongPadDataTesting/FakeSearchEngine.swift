import Foundation
import SongPadModel

public final class FakeSearchEngine: SearchEngine, @unchecked Sendable {
    public let store: InMemoryStore

    public init(store: InMemoryStore = InMemoryStore()) {
        self.store = store
    }

    public func searchGlobal(query: String) -> AsyncStream<SearchResults> {
        search(query: query, songId: nil)
    }

    public func searchInSong(songId: String, query: String) -> AsyncStream<SearchResults> {
        search(query: query, songId: songId)
    }

    private func search(query: String, songId: String?) -> AsyncStream<SearchResults> {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            return AsyncStream { continuation in
                continuation.yield(.empty)
                continuation.finish()
            }
        }
        let store = self.store
        return combineSnapshotStreams(
            observing: [
                { AsyncStream { c in let t = Task { for await _ in store.songs.stream() { c.yield(()) } }; c.onTermination = { _ in t.cancel() } } },
                { AsyncStream { c in let t = Task { for await _ in store.takes.stream() { c.yield(()) } }; c.onTermination = { _ in t.cancel() } } },
                { AsyncStream { c in let t = Task { for await _ in store.documents.stream() { c.yield(()) } }; c.onTermination = { _ in t.cancel() } } },
                { AsyncStream { c in let t = Task { for await _ in store.notes.stream() { c.yield(()) } }; c.onTermination = { _ in t.cancel() } } },
            ],
            snapshot: {
                @Sendable func hit(_ text: String) -> Bool {
                    text.range(of: q, options: .caseInsensitive) != nil
                }
                @Sendable func snip(_ text: String) -> String {
                    guard let range = text.range(of: q, options: .caseInsensitive) else { return text }
                    return "\(text[..<range.lowerBound])<b>\(text[range])</b>\(text[range.upperBound...])"
                }

                let songMatches: [SongMatch] = songId == nil
                    ? store.songs.value.values
                        .filter { !$0.meta.deleted && hit($0.name) }
                        .map { SongMatch(songId: $0.id, name: $0.name, snippet: snip($0.name), rank: -1.0) }
                    : []

                let lyricMatches: [SectionMatch] = store.documents.value.values
                    .filter { !$0.meta.deleted && (songId == nil || $0.songId == songId) }
                    .flatMap { doc in
                        doc.sections
                            .filter { hit($0.bodyText) || hit($0.displayLabel) }
                            .map {
                                SectionMatch(
                                    sectionId: $0.id,
                                    songId: doc.songId ?? "",
                                    label: $0.displayLabel,
                                    snippet: snip($0.bodyText),
                                    rank: -1.0,
                                    documentId: doc.id
                                )
                            }
                    }

                let noteMatches: [NoteMatch] = store.notes.value.values
                    .filter { !$0.meta.deleted && (songId == nil || $0.songId == songId) && hit($0.bodyText) }
                    .map { NoteMatch(noteId: $0.id, songId: $0.songId, snippet: snip($0.bodyText), rank: -1.0) }

                let takeMatches: [TakeMatch] = store.takes.value.values
                    .filter { !$0.meta.deleted && (songId == nil || $0.songId == songId) && hit($0.name) }
                    .map { TakeMatch(takeId: $0.id, songId: $0.songId, name: $0.name, snippet: snip($0.name), rank: -1.0) }

                return SearchResults(songs: songMatches, lyrics: lyricMatches, notes: noteMatches, takes: takeMatches)
            }
        )
    }
}
