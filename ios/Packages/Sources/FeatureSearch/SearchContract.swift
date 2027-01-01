import Foundation
import SongPadModel

/// Narrows which of `SearchResults`'s already-separated category lists are shown.
/// Purely a display concern: the query still fetches every category, so switching filters is instant.
public enum SearchFilter: String, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case all = "ALL"
    case songs = "SONGS"
    case lyrics = "LYRICS"
    case notes = "NOTES"
    case takes = "TAKES"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .all: return "All"
        case .songs: return "Songs"
        case .lyrics: return "Lyrics"
        case .notes: return "Notes"
        case .takes: return "Takes"
        }
    }
}

public enum SearchState: Sendable, Equatable, Hashable {
    case idle(query: String = "")
    case searching(query: String)
    case noResults(query: String)
    case results(query: String, results: SearchResults)
    case failed(query: String, message: String)

    public var query: String {
        switch self {
        case .idle(let query),
             .searching(let query),
             .noResults(let query),
             .results(let query, _),
             .failed(let query, _):
            return query
        }
    }
}
