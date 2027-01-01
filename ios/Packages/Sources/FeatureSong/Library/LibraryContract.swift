import Foundation
import SongPadModel

/// Filter chips shown in the horizontally scrollable Library filter row.
public enum LibraryFilter: String, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case all = "ALL"
    case favorites = "FAVORITES"
    case ongoing = "ONGOING"
    case finished = "FINISHED"
    case reminders = "REMINDERS"
    case archived = "ARCHIVED"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .all: return "All"
        case .favorites: return "Favorites"
        case .ongoing: return "Ongoing"
        case .finished: return "Finished"
        case .reminders: return "Reminders"
        case .archived: return "Archived"
        }
    }

    public var songFilterOrNil: SongFilter? {
        switch self {
        case .all: return .all
        case .favorites: return .favorites
        case .ongoing: return .ongoing
        case .finished: return .finished
        case .reminders: return nil
        case .archived: return .archived
        }
    }

    public static func fromSongFilter(_ filter: SongFilter) -> LibraryFilter {
        switch filter {
        case .all: return .all
        case .favorites: return .favorites
        case .ongoing: return .ongoing
        case .finished: return .finished
        case .archived: return .archived
        }
    }
}

/// Sort options shown in the lightweight Sort bottom sheet on the Library screen.
public enum LibrarySortOrder: String, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case lastUpdated = "LAST_UPDATED"
    case dateCreated = "DATE_CREATED"
    case titleAZ = "TITLE_AZ"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .lastUpdated: return "Last updated"
        case .dateCreated: return "Date created"
        case .titleAZ: return "Title (A–Z)"
        }
    }
}

public enum LibraryState: Sendable, Equatable {
    case loading(
        filter: LibraryFilter = .all,
        sortOrder: LibrarySortOrder = .lastUpdated
    )
    case emptyLibrary(
        disclosure: QualityDisclosureState,
        playbackError: String? = nil,
        sortOrder: LibrarySortOrder = .lastUpdated
    )
    case populated(
        songs: [Song],
        unassignedTakes: [Take],
        disclosure: QualityDisclosureState,
        nowPlaying: NowPlaying?,
        unassignedLyrics: [LyricsDocument] = [],
        playbackError: String? = nil,
        isTakeSelectionMode: Bool = false,
        selectedTakeIds: Set<String> = [],
        sortOrder: LibrarySortOrder = .lastUpdated,
        activeReminderSongIds: Set<String> = []
    )
    case filtered(
        filter: LibraryFilter,
        songs: [Song],
        unassignedTakes: [Take],
        disclosure: QualityDisclosureState,
        nowPlaying: NowPlaying?,
        unassignedLyrics: [LyricsDocument] = [],
        playbackError: String? = nil,
        isTakeSelectionMode: Bool = false,
        selectedTakeIds: Set<String> = [],
        sortOrder: LibrarySortOrder = .lastUpdated,
        activeReminderSongIds: Set<String> = []
    )

    public var filter: LibraryFilter {
        switch self {
        case .loading(let filter, _): return filter
        case .emptyLibrary: return .all
        case .populated: return .all
        case .filtered(let filter, _, _, _, _, _, _, _, _, _, _): return filter
        }
    }

    public var sortOrder: LibrarySortOrder {
        switch self {
        case .loading(_, let sortOrder),
             .emptyLibrary(_, _, let sortOrder),
             .populated(_, _, _, _, _, _, _, _, let sortOrder, _),
             .filtered(_, _, _, _, _, _, _, _, _, let sortOrder, _):
            return sortOrder
        }
    }

    public var activeReminderSongIds: Set<String> {
        switch self {
        case .populated(_, _, _, _, _, _, _, _, _, let ids),
             .filtered(_, _, _, _, _, _, _, _, _, _, let ids):
            return ids
        case .loading, .emptyLibrary:
            return []
        }
    }

    public var disclosure: QualityDisclosureState {
        switch self {
        case .loading: return .hidden
        case .emptyLibrary(let disclosure, _, _),
             .populated(_, _, let disclosure, _, _, _, _, _, _, _),
             .filtered(_, _, _, let disclosure, _, _, _, _, _, _, _):
            return disclosure
        }
    }

    public var nowPlaying: NowPlaying? {
        switch self {
        case .loading, .emptyLibrary: return nil
        case .populated(_, _, _, let np, _, _, _, _, _, _),
             .filtered(_, _, _, _, let np, _, _, _, _, _, _):
            return np
        }
    }

    public var playbackError: String? {
        switch self {
        case .loading: return nil
        case .emptyLibrary(_, let error, _),
             .populated(_, _, _, _, _, let error, _, _, _, _),
             .filtered(_, _, _, _, _, _, let error, _, _, _, _):
            return error
        }
    }

    public var isTakeSelectionMode: Bool {
        switch self {
        case .populated(_, _, _, _, _, _, let mode, _, _, _),
             .filtered(_, _, _, _, _, _, _, let mode, _, _, _):
            return mode
        case .loading, .emptyLibrary:
            return false
        }
    }

    public var selectedTakeIds: Set<String> {
        switch self {
        case .populated(_, _, _, _, _, _, _, let ids, _, _),
             .filtered(_, _, _, _, _, _, _, _, let ids, _, _):
            return ids
        case .loading, .emptyLibrary:
            return []
        }
    }

    public var songs: [Song] {
        switch self {
        case .populated(let songs, _, _, _, _, _, _, _, _, _),
             .filtered(_, let songs, _, _, _, _, _, _, _, _, _):
            return songs
        case .loading, .emptyLibrary:
            return []
        }
    }

    public var unassignedTakes: [Take] {
        switch self {
        case .populated(_, let takes, _, _, _, _, _, _, _, _),
             .filtered(_, _, let takes, _, _, _, _, _, _, _, _):
            return takes
        case .loading, .emptyLibrary:
            return []
        }
    }

    public var unassignedLyrics: [LyricsDocument] {
        switch self {
        case .populated(_, _, _, _, let docs, _, _, _, _, _),
             .filtered(_, _, _, _, _, let docs, _, _, _, _, _):
            return docs
        case .loading, .emptyLibrary:
            return []
        }
    }
}

public struct LibraryImportSheetState: Sendable, Equatable, Hashable {
    public var isBusy: Bool
    public var statusTitle: String?
    public var statusBody: String?
    public var isError: Bool
    public var importedSongId: String?

    public init(
        isBusy: Bool = false,
        statusTitle: String? = nil,
        statusBody: String? = nil,
        isError: Bool = false,
        importedSongId: String? = nil
    ) {
        self.isBusy = isBusy
        self.statusTitle = statusTitle
        self.statusBody = statusBody
        self.isError = isError
        self.importedSongId = importedSongId
    }
}

public enum LibrarySheet: Sendable, Equatable, Identifiable {
    case sortOptions
    case unfiledTakeOptions(Take)
    case assignTake(take: Take, songs: [Song])
    case newSongForTake(Take)
    case renameUnfiledTake(Take)
    case confirmDeleteTake(Take)
    case confirmDeleteTakes([Take])
    case unfiledLyricsOptions(LyricsDocument)
    case assignLyrics(document: LyricsDocument, songs: [Song])
    case newSongForLyrics(LyricsDocument)
    case editStandaloneLyrics(documentId: String)
    case renameStandaloneLyrics(document: LyricsDocument, returnToEditor: Bool)
    case confirmDeleteStandaloneLyrics(LyricsDocument)
    case songOptions(Song)
    case renameSong(Song)
    case confirmDeleteSong(Song)
    case importSheet(LibraryImportSheetState)

    public var id: String {
        switch self {
        case .sortOptions: return "sortOptions"
        case .unfiledTakeOptions(let take): return "unfiledTakeOptions:\(take.id)"
        case .assignTake(let take, _): return "assignTake:\(take.id)"
        case .newSongForTake(let take): return "newSongForTake:\(take.id)"
        case .renameUnfiledTake(let take): return "renameUnfiledTake:\(take.id)"
        case .confirmDeleteTake(let take): return "confirmDeleteTake:\(take.id)"
        case .confirmDeleteTakes(let takes): return "confirmDeleteTakes:\(takes.map(\.id).joined(separator: ","))"
        case .unfiledLyricsOptions(let doc): return "unfiledLyricsOptions:\(doc.id)"
        case .assignLyrics(let doc, _): return "assignLyrics:\(doc.id)"
        case .newSongForLyrics(let doc): return "newSongForLyrics:\(doc.id)"
        case .editStandaloneLyrics(let docId): return "editStandaloneLyrics:\(docId)"
        case .renameStandaloneLyrics(let doc, let ret): return "renameStandaloneLyrics:\(doc.id):\(ret)"
        case .confirmDeleteStandaloneLyrics(let doc): return "confirmDeleteStandaloneLyrics:\(doc.id)"
        case .songOptions(let song): return "songOptions:\(song.id)"
        case .renameSong(let song): return "renameSong:\(song.id)"
        case .confirmDeleteSong(let song): return "confirmDeleteSong:\(song.id)"
        case .importSheet: return "importSheet"
        }
    }
}
