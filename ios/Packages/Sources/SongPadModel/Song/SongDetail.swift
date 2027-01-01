import Foundation

public struct SongDetail: Sendable, Equatable, Hashable {
    public let song: Song
    public let takes: [Take]
    public let lyrics: LyricsDocument?
    public let notes: [Note]

    public init(song: Song, takes: [Take], lyrics: LyricsDocument?, notes: [Note]) {
        self.song = song
        self.takes = takes
        self.lyrics = lyrics
        self.notes = notes
    }

    public var recentActivity: [SongActivity] {
        var items: [SongActivity] = []
        items.reserveCapacity(takes.count + notes.count + (lyrics?.sections.count ?? 0))
        for take in takes {
            items.append(.takeSaved(take))
        }
        for note in notes {
            items.append(.noteAdded(note))
        }
        if let sections = lyrics?.sections {
            for section in sections where !section.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                items.append(.sectionEdited(section))
            }
        }
        return items.sorted { $0.at > $1.at }
    }
}

public enum SongActivity: Sendable, Equatable, Hashable, Identifiable {
    case takeSaved(Take)
    case noteAdded(Note)
    case sectionEdited(Section)

    public var id: String {
        switch self {
        case .takeSaved(let take): return "take:\(take.id)"
        case .noteAdded(let note): return "note:\(note.id)"
        case .sectionEdited(let section): return "section:\(section.id)"
        }
    }

    public var at: Int64 {
        switch self {
        case .takeSaved(let take): return take.meta.updatedAt
        case .noteAdded(let note): return note.meta.updatedAt
        case .sectionEdited(let section): return section.meta.updatedAt
        }
    }
}
