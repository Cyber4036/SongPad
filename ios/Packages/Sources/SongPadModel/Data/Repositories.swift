import Foundation

public protocol TakeRepository: Sendable {
    func observeForSong(songId: String) -> AsyncStream<[Take]>
    func observeUnassigned() -> AsyncStream<[Take]>
    func commit(draft: TakeDraft) async -> Result<Take, DomainException>
    func assignToSong(takeId: String, songId: String) async -> Result<Void, DomainException>
    func rename(takeId: String, name: String) async -> Result<Void, DomainException>
    func softDelete(takeId: String) async -> Result<Void, DomainException>
    func findOrphaned() async -> [OrphanedTake]

    func observeTake(takeId: String) -> AsyncStream<Take?>
    func getTake(takeId: String) async -> Take?
    func markTranscoded(
        takeId: String,
        storedRelativePath: String,
        mimeType: String,
        byteSize: Int64
    ) async -> Result<Void, DomainException>
    func markFailed(takeId: String) async -> Result<Void, DomainException>
    func markOrphaned(takeId: String) async -> Result<Void, DomainException>
    func recoverOrphan(_ orphan: OrphanedTake, name: String) async -> Result<Take, DomainException>
    func hardDeleteOrphan(takeId: String) async -> Result<Void, DomainException>
    func duplicate(takeId: String) async -> Result<Take, DomainException>
    func nextDefaultName(type: TakeType) async -> String
    func nextDefaultNameForPrefix(_ prefix: String) async -> String
}

public extension TakeRepository {
    func nextDefaultName(type: TakeType) async -> String {
        AutoIncrementNaming.nextName(prefix: AutoIncrementNaming.takePrefix(type), existingNames: [])
    }

    func nextDefaultNameForPrefix(_ prefix: String) async -> String {
        AutoIncrementNaming.nextName(prefix: prefix, existingNames: [])
    }
}

public protocol SongRepository: Sendable {
    func observeSongs(filter: SongFilter) -> AsyncStream<[Song]>
    func observeSong(songId: String) -> AsyncStream<SongDetail?>
    func create(name: String, adoptTakeId: String?) async -> Result<Song, DomainException>
    func setStatus(songId: String, status: SongStatus) async -> Result<Void, DomainException>
    func toggleFavorite(songId: String) async -> Result<Void, DomainException>
    func softDelete(songId: String) async -> Result<Void, DomainException>

    func rename(songId: String, name: String) async -> Result<Void, DomainException>
    func getSong(songId: String) async -> Song?
    func nameExists(_ name: String, excludeId: String?) async -> Bool
}

public extension SongRepository {
    func create(name: String) async -> Result<Song, DomainException> {
        await create(name: name, adoptTakeId: nil)
    }

    func nameExists(_ name: String) async -> Bool {
        await nameExists(name, excludeId: nil)
    }
}

public struct SearchResults: Sendable, Equatable, Hashable {
    public static let empty = SearchResults(songs: [], lyrics: [], notes: [], takes: [])

    public let songs: [SongMatch]
    public let lyrics: [SectionMatch]
    public let notes: [NoteMatch]
    public let takes: [TakeMatch]

    public init(
        songs: [SongMatch],
        lyrics: [SectionMatch],
        notes: [NoteMatch],
        takes: [TakeMatch]
    ) {
        self.songs = songs
        self.lyrics = lyrics
        self.notes = notes
        self.takes = takes
    }

    public var isEmpty: Bool {
        songs.isEmpty && lyrics.isEmpty && notes.isEmpty && takes.isEmpty
    }

    public var total: Int {
        songs.count + lyrics.count + notes.count + takes.count
    }
}

public struct SongMatch: Sendable, Equatable, Hashable, Identifiable {
    public var id: String { songId }
    public let songId: String
    public let name: String
    public let snippet: String
    public let rank: Double

    public init(songId: String, name: String, snippet: String, rank: Double) {
        self.songId = songId
        self.name = name
        self.snippet = snippet
        self.rank = rank
    }
}

public struct SectionMatch: Sendable, Equatable, Hashable, Identifiable {
    public var id: String { sectionId }
    public let sectionId: String
    public let songId: String
    public let label: String
    public let snippet: String
    public let rank: Double
    public let documentId: String

    public init(
        sectionId: String,
        songId: String,
        label: String,
        snippet: String,
        rank: Double,
        documentId: String = ""
    ) {
        self.sectionId = sectionId
        self.songId = songId
        self.label = label
        self.snippet = snippet
        self.rank = rank
        self.documentId = documentId
    }
}

public struct NoteMatch: Sendable, Equatable, Hashable, Identifiable {
    public var id: String { noteId }
    public let noteId: String
    public let songId: String
    public let snippet: String
    public let rank: Double

    public init(noteId: String, songId: String, snippet: String, rank: Double) {
        self.noteId = noteId
        self.songId = songId
        self.snippet = snippet
        self.rank = rank
    }
}

public struct TakeMatch: Sendable, Equatable, Hashable, Identifiable {
    public var id: String { takeId }
    public let takeId: String
    public let songId: String?
    public let name: String
    public let snippet: String
    public let rank: Double

    public init(takeId: String, songId: String?, name: String, snippet: String, rank: Double) {
        self.takeId = takeId
        self.songId = songId
        self.name = name
        self.snippet = snippet
        self.rank = rank
    }
}

public protocol SearchEngine: Sendable {
    func searchGlobal(query: String) -> AsyncStream<SearchResults>
    func searchInSong(songId: String, query: String) -> AsyncStream<SearchResults>
}

public protocol LyricsRepository: Sendable {
    func observeDocument(songId: String) -> AsyncStream<LyricsDocument?>
    func ensureDocument(songId: String) async -> Result<LyricsDocument, DomainException>
    func insertSection(songId: String, tag: SectionTag, customLabel: String?, atIndex: Int?) async -> Result<Section, DomainException>
    func updateSectionText(sectionId: String, bodyText: String) async -> Result<Void, DomainException>
    func updateSectionTag(sectionId: String, tag: SectionTag, customLabel: String?) async -> Result<Void, DomainException>
    func moveSection(sectionId: String, toIndex: Int) async -> Result<Void, DomainException>
    func deleteSection(sectionId: String) async -> Result<Void, DomainException>

    func observeDocumentById(_ documentId: String) -> AsyncStream<LyricsDocument?>
    func observeUnassigned() -> AsyncStream<[LyricsDocument]>
    func getDocumentById(_ documentId: String) async -> LyricsDocument?
    func createStandalone(name: String?) async -> Result<LyricsDocument, DomainException>
    func insertSectionInDocument(documentId: String, tag: SectionTag, customLabel: String?, atIndex: Int?) async -> Result<Section, DomainException>
    func renameDocument(documentId: String, name: String) async -> Result<Void, DomainException>
    func assignToSong(documentId: String, songId: String) async -> Result<Void, DomainException>
    func deleteDocument(documentId: String) async -> Result<Void, DomainException>

    func saveSectionDraft(sectionId: String, bodyText: String)
    func getSectionDraft(sectionId: String) -> String?
    func observeSectionDrafts() -> AsyncStream<[String: String]>
    func flushDrafts() async -> Result<Void, DomainException>
}

public extension LyricsRepository {
    func insertSection(songId: String, tag: SectionTag, customLabel: String? = nil, atIndex: Int? = nil) async -> Result<Section, DomainException> {
        await insertSection(songId: songId, tag: tag, customLabel: customLabel, atIndex: atIndex)
    }

    func updateSectionTag(sectionId: String, tag: SectionTag) async -> Result<Void, DomainException> {
        await updateSectionTag(sectionId: sectionId, tag: tag, customLabel: nil)
    }

    func createStandalone() async -> Result<LyricsDocument, DomainException> {
        await createStandalone(name: nil)
    }
}

public protocol NoteRepository: Sendable {
    func observeForSong(songId: String) -> AsyncStream<[Note]>
    func create(draft: NoteDraft) async -> Result<Note, DomainException>
    func update(noteId: String, bodyText: String) async -> Result<Void, DomainException>
    func softDelete(noteId: String) async -> Result<Void, DomainException>
}

public protocol NudgeRepository: Sendable {
    func observeHistory() -> AsyncStream<[Nudge]>
    func record(candidate: NudgeCandidate, title: String, body: String) async -> Result<Nudge, DomainException>
    func markRead(nudgeId: String) async -> Result<Void, DomainException>
    func snapshot() async -> NudgeSnapshot
    func targetExists(songId: String?, takeId: String?) async -> Bool
}

public protocol ExportSourceResolver: Sendable {
    func resolve(takeId: String) async -> Result<ExportSource, DomainException>
}

public protocol SettingsRepository: Sendable {
    var qualityModeStream: AsyncStream<QualityMode> { get }
    var currentQualityMode: QualityMode { get }
    func setQualityMode(_ mode: QualityMode) async

    var firstSaveDisclosureDismissedStream: AsyncStream<Bool> { get }
    var isFirstSaveDisclosureDismissed: Bool { get }
    func dismissFirstSaveDisclosure() async

    var exportDisclosureSeenStream: AsyncStream<Bool> { get }
    var isExportDisclosureSeen: Bool { get }
    func markExportDisclosureSeen() async

    var nudgesEnabledStream: AsyncStream<Bool> { get }
    var areNudgesEnabled: Bool { get }
    func setNudgesEnabled(_ enabled: Bool) async

    var lastNudgeAtMillisStream: AsyncStream<Int64?> { get }
    var currentLastNudgeAtMillis: Int64? { get }
    func setLastNudgeAt(_ millis: Int64) async

    var themeVariantStream: AsyncStream<String?> { get }
    var currentThemeVariant: String? { get }
    func setThemeVariant(_ name: String?) async

    var hasSavedFirstTakeStream: AsyncStream<Bool> { get }
    var hasSavedFirstTake: Bool { get }
    func markFirstTakeSaved() async
}
