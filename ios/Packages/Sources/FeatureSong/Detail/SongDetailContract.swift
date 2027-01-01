import Foundation
import SongPadModel

public enum SongDetailTab: String, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case home = "HOME"
    case lyrics = "LYRICS"
    case takes = "TAKES"
    case notes = "NOTES"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .home: return "Home"
        case .lyrics: return "Lyrics"
        case .takes: return "Takes"
        case .notes: return "Notes"
        }
    }
}

public enum TakeFilter: String, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case all = "ALL"
    case voice = "VOICE"
    case piano = "PIANO"
    case voicePiano = "VOICE_PIANO"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .all: return "All"
        case .voice: return "Voice"
        case .piano: return "Piano"
        case .voicePiano: return "Voice + Piano"
        }
    }

    public var takeType: TakeType? {
        switch self {
        case .all: return nil
        case .voice: return .voice
        case .piano: return .piano
        case .voicePiano: return .voicePiano
        }
    }
}

public struct NowPlaying: Sendable, Equatable, Hashable {
    public let take: Take
    public let isPlaying: Bool
    public let positionMs: Int64
    public let durationMs: Int64
    public let peaks: [Float]
    public let pianoTimeline: PianoNoteTimeline

    public init(
        take: Take,
        isPlaying: Bool,
        positionMs: Int64,
        durationMs: Int64,
        peaks: [Float],
        pianoTimeline: PianoNoteTimeline = .empty
    ) {
        self.take = take
        self.isPlaying = isPlaying
        self.positionMs = positionMs
        self.durationMs = durationMs
        self.peaks = peaks
        self.pianoTimeline = pianoTimeline
    }

    public var progress: Float {
        guard durationMs > 0 else { return 0 }
        return min(max(Float(positionMs) / Float(durationMs), 0), 1)
    }
}

public enum TakeListState: Sendable, Equatable {
    case empty(filter: TakeFilter)
    case populated(filter: TakeFilter, takes: [Take])
    case playing(filter: TakeFilter, takes: [Take], playing: NowPlaying)
    /// At least one take is still transcoding — playable from raw PCM, so no spinner.
    case transcoding(filter: TakeFilter, takes: [Take], transcodingIds: Set<String>, playing: NowPlaying?)
    case unavailable(filter: TakeFilter, takes: [Take], takeId: String, reason: String)

    public var filter: TakeFilter {
        switch self {
        case .empty(let filter),
             .populated(let filter, _),
             .playing(let filter, _, _),
             .transcoding(let filter, _, _, _),
             .unavailable(let filter, _, _, _):
            return filter
        }
    }

    public var takesOrEmpty: [Take] {
        switch self {
        case .empty: return []
        case .populated(_, let takes),
             .playing(_, let takes, _),
             .transcoding(_, let takes, _, _),
             .unavailable(_, let takes, _, _):
            return takes
        }
    }
}

public enum LyricsState: Sendable, Equatable {
    case empty
    case editing(document: LyricsDocument, dirtySectionId: String?)
    case autosaved(document: LyricsDocument)
    case sectionInserting(document: LyricsDocument?, atIndex: Int?)

    public var documentOrNull: LyricsDocument? {
        switch self {
        case .empty: return nil
        case .editing(let document, _): return document
        case .autosaved(let document): return document
        case .sectionInserting(let document, _): return document
        }
    }
}

public enum NotesState: Sendable, Equatable {
    case empty(notes: [Note] = [])
    case composing(notes: [Note], draftText: String, editingNoteId: String?)
    case mediaAttached(notes: [Note], draftText: String, mediaUri: String)
    case voiceRecording(notes: [Note], draftText: String)
    case saved(notes: [Note])
    case invalidEmpty(notes: [Note], draftText: String)

    public var notes: [Note] {
        switch self {
        case .empty(let notes),
             .composing(let notes, _, _),
             .mediaAttached(let notes, _, _),
             .voiceRecording(let notes, _),
             .saved(let notes),
             .invalidEmpty(let notes, _):
            return notes
        }
    }
}

public enum SongDetailState: Sendable, Equatable {
    case loading
    case notFound
    case loaded(
        song: Song,
        tab: SongDetailTab,
        activity: [SongActivity],
        takes: TakeListState,
        lyrics: LyricsState,
        notes: NotesState,
        nowPlaying: NowPlaying?,
        isTakeSelectionMode: Bool = false,
        selectedTakeIds: Set<String> = [],
        activeSongReminder: ReminderItem? = nil,
        activeTakeReminders: [String: ReminderItem] = [:]
    )
}

public struct SongDetailImportSheetState: Sendable, Equatable, Hashable {
    public var isBusy: Bool
    public var statusTitle: String?
    public var statusBody: String?
    public var isError: Bool

    public init(
        isBusy: Bool = false,
        statusTitle: String? = nil,
        statusBody: String? = nil,
        isError: Bool = false
    ) {
        self.isBusy = isBusy
        self.statusTitle = statusTitle
        self.statusBody = statusBody
        self.isError = isError
    }
}

public enum SongDetailDialog: Sendable, Equatable, Identifiable {
    case songOptions
    case setReminder(targetTake: Take? = nil)
    case renameSong
    case takeOptions(Take)
    case renameTake(Take)
    case moveTake(take: Take, songs: [Song])
    case confirmDeleteTake(Take)
    case confirmDeleteTakes([Take])
    case sectionOptions(Section)
    case retagSection(Section)
    case confirmDeleteSection(sectionId: String, label: String)
    case noteOptions(Note)
    case confirmDeleteNote(noteId: String)
    case confirmDeleteSong
    case importSheet(SongDetailImportSheetState)

    public var id: String {
        switch self {
        case .songOptions: return "songOptions"
        case .setReminder(let take): return "setReminder:\(take?.id ?? "song")"
        case .renameSong: return "renameSong"
        case .takeOptions(let take): return "takeOptions:\(take.id)"
        case .renameTake(let take): return "renameTake:\(take.id)"
        case .moveTake(let take, _): return "moveTake:\(take.id)"
        case .confirmDeleteTake(let take): return "confirmDeleteTake:\(take.id)"
        case .confirmDeleteTakes(let takes): return "confirmDeleteTakes:\(takes.map(\.id).joined(separator: ","))"
        case .sectionOptions(let section): return "sectionOptions:\(section.id)"
        case .retagSection(let section): return "retagSection:\(section.id)"
        case .confirmDeleteSection(let sectionId, _): return "confirmDeleteSection:\(sectionId)"
        case .noteOptions(let note): return "noteOptions:\(note.id)"
        case .confirmDeleteNote(let noteId): return "confirmDeleteNote:\(noteId)"
        case .confirmDeleteSong: return "confirmDeleteSong"
        case .importSheet: return "importSheet"
        }
    }
}
