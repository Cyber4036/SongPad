import Foundation
import Observation
import SongPadModel

@MainActor
@Observable
public final class LibraryStore {
    @ObservationIgnored private let songs: any SongRepository
    @ObservationIgnored private let takes: any TakeRepository
    @ObservationIgnored private let settings: any SettingsRepository
    @ObservationIgnored private let createSongFromTake: CreateSongFromTakeUseCase
    @ObservationIgnored private let assignTakeToSong: AssignTakeToSongUseCase
    @ObservationIgnored private let recoveryCoordinator: (any LibraryRecoveryCoordinating)?
    @ObservationIgnored private let recoverTake: RecoverTakeUseCase
    @ObservationIgnored private let playback: any PlaybackController
    @ObservationIgnored private let peaksLoader: PeaksLoader
    @ObservationIgnored private let logger: any Logger
    @ObservationIgnored private let searchEngine: any SearchEngine
    @ObservationIgnored private let lyrics: any LyricsRepository
    @ObservationIgnored private let createSongFromLyrics: CreateSongFromLyricsUseCase
    @ObservationIgnored private let assignLyricsToSong: AssignLyricsToSongUseCase
    @ObservationIgnored private let nudges: any NudgeRepository
    @ObservationIgnored private let importer: (any SongPadImporter)?
    @ObservationIgnored private let pianoTimelineLoader: PianoTimelineLoader
    @ObservationIgnored private let pianoSampler: (any PianoSamplerEngine)?

    @ObservationIgnored private let tasks = SongTaskBag()
    @ObservationIgnored private var pianoAuditionArmed = false
    @ObservationIgnored private var loadingPianoIds = Set<String>()
    @ObservationIgnored private var peaksCache: [String: [Float]] = [:]
    @ObservationIgnored private var pianoCache: [String: PianoNoteTimeline] = [:]

    // Cached reactive slices
    @ObservationIgnored private var currentFilter: LibraryFilter = .all
    @ObservationIgnored private var currentSortOrder: LibrarySortOrder = .lastUpdated
    @ObservationIgnored private var songsSlice: [Song] = []
    @ObservationIgnored private var unassignedTakesSlice: [Take] = []
    @ObservationIgnored private var unassignedLyricsSlice: [LyricsDocument] = []
    @ObservationIgnored private var activeReminderSongIdsSlice: Set<String> = []
    @ObservationIgnored private var playbackStateSlice: PlaybackState = .idle
    @ObservationIgnored private var playbackErrorMsg: String?
    @ObservationIgnored private var takeSelectionSet: Set<String>?
    @ObservationIgnored private var hasSavedFirstTakeSlice = false
    @ObservationIgnored private var firstSaveDismissedSlice = false
    @ObservationIgnored private var qualityModeSlice: QualityMode = .standard

    @ObservationIgnored private var songsLoaded = false
    @ObservationIgnored private var takesLoaded = false
    @ObservationIgnored private var lyricsLoaded = false

    // Public observable state
    public var playbackController: any PlaybackController { playback }
    public private(set) var state: LibraryState = .loading()
    public var sheet: LibrarySheet?
    public private(set) var recoveryState: LibraryRecoveryState = .none
    public private(set) var searchQuery: String = ""
    public private(set) var searchResults: SearchResults?
    public private(set) var lastError: (any DomainError)?

    public var searchQueryText: String {
        get { searchQuery }
        set { setSearchQuery(newValue) }
    }

    public init(
        songs: any SongRepository,
        takes: any TakeRepository,
        settings: any SettingsRepository,
        createSongFromTake: CreateSongFromTakeUseCase? = nil,
        assignTakeToSong: AssignTakeToSongUseCase? = nil,
        recoveryCoordinator: (any LibraryRecoveryCoordinating)? = nil,
        recoverTake: RecoverTakeUseCase,
        playback: any PlaybackController,
        peaksLoader: @escaping PeaksLoader = { _ in [] },
        logger: any Logger = NoopLogger.shared,
        searchEngine: any SearchEngine,
        lyrics: any LyricsRepository,
        createSongFromLyrics: CreateSongFromLyricsUseCase? = nil,
        assignLyricsToSong: AssignLyricsToSongUseCase? = nil,
        nudges: any NudgeRepository,
        importer: (any SongPadImporter)? = nil,
        pianoTimelineLoader: @escaping PianoTimelineLoader = { _ in .empty },
        pianoSampler: (any PianoSamplerEngine)? = nil
    ) {
        self.songs = songs
        self.takes = takes
        self.settings = settings
        self.createSongFromTake = createSongFromTake ?? CreateSongFromTakeUseCase(songs: songs)
        self.assignTakeToSong = assignTakeToSong ?? AssignTakeToSongUseCase(takes: takes, songs: songs)
        self.recoveryCoordinator = recoveryCoordinator
        self.recoverTake = recoverTake
        self.playback = playback
        self.peaksLoader = peaksLoader
        self.logger = logger
        self.searchEngine = searchEngine
        self.lyrics = lyrics
        self.createSongFromLyrics = createSongFromLyrics ?? CreateSongFromLyricsUseCase(songs: songs, lyrics: lyrics)
        self.assignLyricsToSong = assignLyricsToSong ?? AssignLyricsToSongUseCase(lyrics: lyrics, songs: songs)
        self.nudges = nudges
        self.importer = importer
        self.pianoTimelineLoader = pianoTimelineLoader
        self.pianoSampler = pianoSampler

        self.hasSavedFirstTakeSlice = settings.hasSavedFirstTake
        self.firstSaveDismissedSlice = settings.isFirstSaveDisclosureDismissed
        self.qualityModeSlice = settings.currentQualityMode
        self.playbackStateSlice = playback.currentState
        self.recoveryState = recoveryCoordinator?.currentState ?? .none

        startObserving()
    }

    deinit {
        tasks.cancelAll()
    }

    private func startObserving() {
        let lyricsRepo = self.lyrics
        tasks.set(Task {
            _ = await lyricsRepo.flushDrafts()
        }, forKey: "flushDraftsOnInit")

        observeSongsStream()

        let takesRepo = self.takes
        tasks.set(Task { [weak self] in
            for await list in takesRepo.observeUnassigned() {
                guard !Task.isCancelled, let self else { break }
                self.unassignedTakesSlice = list
                self.takesLoaded = true
                self.recomputeState()
            }
        }, forKey: "unassignedTakes")

        tasks.set(Task { [weak self] in
            for await list in lyricsRepo.observeUnassigned() {
                guard !Task.isCancelled, let self else { break }
                self.unassignedLyricsSlice = list
                self.lyricsLoaded = true
                self.recomputeState()
            }
        }, forKey: "unassignedLyrics")

        let nudgesRepo = self.nudges
        tasks.set(Task { [weak self] in
            for await list in nudgesRepo.observeHistory() {
                guard !Task.isCancelled, let self else { break }
                let ids = Set(
                    list.filter { $0.kind == .userReminder && !$0.isRead && !$0.meta.deleted }
                        .compactMap(\.targetSongId)
                )
                if self.activeReminderSongIdsSlice != ids {
                    self.activeReminderSongIdsSlice = ids
                    self.recomputeState()
                }
            }
        }, forKey: "nudges")

        let playbackCtrl = self.playback
        tasks.set(Task { [weak self] in
            for await p in playbackCtrl.stateStream {
                guard !Task.isCancelled, let self else { break }
                let previous = self.playbackStateSlice
                self.playbackStateSlice = p
                if Self.hasDiscretePlaybackChange(from: previous, to: p) {
                    self.recomputeState()
                }
            }
        }, forKey: "playback")

        let settingsRepo = self.settings
        tasks.set(Task { [weak self] in
            for await saved in settingsRepo.hasSavedFirstTakeStream {
                guard !Task.isCancelled, let self else { break }
                self.hasSavedFirstTakeSlice = saved
                self.recomputeState()
            }
        }, forKey: "settingsFirstTake")

        tasks.set(Task { [weak self] in
            for await dismissed in settingsRepo.firstSaveDisclosureDismissedStream {
                guard !Task.isCancelled, let self else { break }
                self.firstSaveDismissedSlice = dismissed
                self.recomputeState()
            }
        }, forKey: "settingsDisclosure")

        tasks.set(Task { [weak self] in
            for await mode in settingsRepo.qualityModeStream {
                guard !Task.isCancelled, let self else { break }
                self.qualityModeSlice = mode
                self.recomputeState()
            }
        }, forKey: "settingsQuality")

        if let recoveryCoordinator {
            tasks.set(Task { [weak self] in
                for await rec in recoveryCoordinator.stateStream {
                    guard !Task.isCancelled, let self else { break }
                    if self.recoveryState != rec {
                        self.recoveryState = rec
                    }
                }
            }, forKey: "recovery")
        }
    }

    private func observeSongsStream() {
        let filter = currentFilter
        let songsRepo = self.songs
        if let songFilter = filter.songFilterOrNil {
            tasks.set(Task { [weak self] in
                for await list in songsRepo.observeSongs(filter: songFilter) {
                    guard !Task.isCancelled, let self else { break }
                    self.songsSlice = list
                    self.songsLoaded = true
                    self.recomputeState()
                }
            }, forKey: "songs")
        } else {
            // REMINDERS filter combines active + archived songs and filters by activeReminderSongIds.
            tasks.set(Task { [weak self] in
                await withTaskGroup(of: Void.self) { group in
                    let merger = RemindersSongMerger()

                    group.addTask {
                        for await active in songsRepo.observeSongs(filter: .all) {
                            guard !Task.isCancelled else { break }
                            let combined = await merger.updateActive(active)
                            await MainActor.run { [weak self] in
                                guard let self else { return }
                                self.songsSlice = combined
                                self.songsLoaded = true
                                self.recomputeState()
                            }
                        }
                    }
                    group.addTask {
                        for await archived in songsRepo.observeSongs(filter: .archived) {
                            guard !Task.isCancelled else { break }
                            let combined = await merger.updateArchived(archived)
                            await MainActor.run { [weak self] in
                                guard let self else { return }
                                self.songsSlice = combined
                                self.songsLoaded = true
                                self.recomputeState()
                            }
                        }
                    }
                }
            }, forKey: "songs")
        }
    }

    private static func hasDiscretePlaybackChange(from previous: PlaybackState, to next: PlaybackState) -> Bool {
        switch (previous, next) {
        case (.idle, .idle):
            return false
        case (.loading(let a), .loading(let b)):
            return a.takeId != b.takeId
        case (.playing(let a, _, let durA), .playing(let b, _, let durB)):
            return a.takeId != b.takeId || (durA <= 0 && durB > 0)
        case (.paused(let a, _, let durA), .paused(let b, _, let durB)):
            return a.takeId != b.takeId || (durA <= 0 && durB > 0)
        case (.ended(let a, let durA), .ended(let b, let durB)):
            return a.takeId != b.takeId || (durA <= 0 && durB > 0)
        case (.error(let a, let errA), .error(let b, let errB)):
            return a?.takeId != b?.takeId || errA != errB
        default:
            return true
        }
    }

    private func recomputeState() {
        guard songsLoaded || takesLoaded || lyricsLoaded else {
            let next: LibraryState = .loading(filter: currentFilter, sortOrder: currentSortOrder)
            if state != next { state = next }
            return
        }

        let baseSongs: [Song]
        if currentFilter == .reminders {
            baseSongs = songsSlice.filter { activeReminderSongIdsSlice.contains($0.id) }
        } else {
            baseSongs = songsSlice
        }
        let sortedSongs = sortSongs(baseSongs, by: currentSortOrder)

        let disclosure: QualityDisclosureState = (
            hasSavedFirstTakeSlice && !firstSaveDismissedSlice && qualityModeSlice == .standard
        ) ? .firstSaveDisclosure(currentModeLabel: qualityModeSlice.displayLabel) : .hidden

        let np = nowPlayingFrom(unassigned: unassignedTakesSlice, playbackState: playbackStateSlice)
        let resolvedError: String? = playbackErrorMsg ?? {
            if case .error(let source, let error) = playbackStateSlice,
               let failedTake = unassignedTakesSlice.first(where: { $0.id == source?.takeId }) {
                return "Playback failed for \"\(failedTake.name)\": \(error.message)"
            }
            return nil
        }()

        let validIds = Set(unassignedTakesSlice.map(\.id))
        let inSelectionMode = takeSelectionSet != nil && currentFilter == .all && !unassignedTakesSlice.isEmpty
        let selectedIds = inSelectionMode ? (takeSelectionSet ?? []).intersection(validIds) : []

        let next: LibraryState
        if currentFilter != .all {
            next = .filtered(
                filter: currentFilter,
                songs: sortedSongs,
                unassignedTakes: unassignedTakesSlice,
                disclosure: disclosure,
                nowPlaying: np,
                unassignedLyrics: unassignedLyricsSlice,
                playbackError: resolvedError,
                isTakeSelectionMode: inSelectionMode,
                selectedTakeIds: selectedIds,
                sortOrder: currentSortOrder,
                activeReminderSongIds: activeReminderSongIdsSlice
            )
        } else if sortedSongs.isEmpty && unassignedTakesSlice.isEmpty && unassignedLyricsSlice.isEmpty {
            next = .emptyLibrary(
                disclosure: disclosure,
                playbackError: resolvedError,
                sortOrder: currentSortOrder
            )
        } else {
            next = .populated(
                songs: sortedSongs,
                unassignedTakes: unassignedTakesSlice,
                disclosure: disclosure,
                nowPlaying: np,
                unassignedLyrics: unassignedLyricsSlice,
                playbackError: resolvedError,
                isTakeSelectionMode: inSelectionMode,
                selectedTakeIds: selectedIds,
                sortOrder: currentSortOrder,
                activeReminderSongIds: activeReminderSongIdsSlice
            )
        }

        if state != next {
            state = next
        }
    }

    private func sortSongs(_ list: [Song], by order: LibrarySortOrder) -> [Song] {
        switch order {
        case .lastUpdated:
            return list.sorted { $0.updatedAt > $1.updatedAt }
        case .dateCreated:
            return list.sorted { $0.createdAt > $1.createdAt }
        case .titleAZ:
            return list.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        }
    }

    // MARK: - Filters & Sort

    public func setFilter(_ filter: LibraryFilter) {
        if filter != .all {
            takeSelectionSet = nil
        }
        guard currentFilter != filter else {
            recomputeState()
            return
        }
        currentFilter = filter
        observeSongsStream()
        recomputeState()
    }

    public func setFilter(_ filter: SongFilter) {
        setFilter(LibraryFilter.fromSongFilter(filter))
    }

    public func openSortSheet() {
        sheet = .sortOptions
    }

    public func setSortOrder(_ order: LibrarySortOrder) {
        currentSortOrder = order
        if case .sortOptions = sheet {
            sheet = nil
        }
        recomputeState()
    }

    // MARK: - Inline Search

    public func setSearchQuery(_ q: String) {
        guard searchQuery != q else { return }
        searchQuery = q
        let trimmed = q.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            tasks.cancel(forKey: "inlineSearch")
            searchResults = nil
            return
        }

        let engine = self.searchEngine
        tasks.set(Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled, let self else { return }
            for await res in engine.searchGlobal(query: trimmed) {
                guard !Task.isCancelled else { break }
                self.searchResults = res
            }
        }, forKey: "inlineSearch")
    }

    public func clearSearch() {
        setSearchQuery("")
    }

    // MARK: - Playback of Unassigned Takes

    public func play(_ take: Take) {
        guard let audio = take.audio else {
            playbackErrorMsg = "Playback failed for \"\(take.name)\": audio file is missing."
            recomputeState()
            return
        }
        guard take.isPlayable else {
            playbackErrorMsg = "Playback failed for \"\(take.name)\": take is not available."
            recomputeState()
            return
        }
        playbackErrorMsg = nil
        loadPeaks(for: take)
        let current = playback.currentState
        if case .paused(let source, _, _) = current, source.takeId == take.id {
            playback.play(source: source)
            return
        }
        playback.play(source: .committedTake(takeId: take.id, relativePath: audio.relativePath, mimeType: audio.mimeType))
    }

    public func ensureTakePlaybackAssetsLoaded(_ take: Take) {
        loadPeaks(for: take)
    }

    public func togglePlayPause(_ take: Take) {
        if case .playing(let source, _, _) = playback.currentState, source.takeId == take.id {
            playback.pause()
        } else {
            play(take)
        }
    }

    public func seekTo(fraction: Float) {
        let clamped = min(max(fraction, 0), 1)
        let duration: Int64
        switch playback.currentState {
        case .playing(_, _, let dur), .paused(_, _, let dur):
            duration = dur
        default:
            return
        }
        playback.seekTo(positionMs: Int64(clamped * Float(duration)))
    }

    public func dismissPlayer() {
        stopPianoAudition()
        playback.stop()
    }

    public func auditionPianoNote(_ midiNote: Int) {
        guard let sampler = pianoSampler else { return }
        tasks.set(Task { [weak self] in
            sampler.loadAsync()
            guard let self else { return }
            if !self.pianoAuditionArmed {
                if case .success = sampler.arm(mode: .voicePiano) {
                    self.pianoAuditionArmed = true
                }
            }
            sampler.noteOn(note: midiNote, velocity: 100)
            try? await Task.sleep(nanoseconds: 650_000_000)
            sampler.noteOff(note: midiNote)
        }, forKey: "audition")
    }

    public func stopPianoAudition() {
        tasks.cancel(forKey: "audition")
        if pianoAuditionArmed {
            pianoSampler?.disarm()
            pianoAuditionArmed = false
        }
    }

    public func dismissPlaybackError() {
        playbackErrorMsg = nil
        if case .error = playback.currentState {
            playback.stop()
        }
        recomputeState()
    }

    private func nowPlayingFrom(unassigned: [Take], playbackState: PlaybackState) -> NowPlaying? {
        guard let source = playbackState.sourceOrNull,
              case .committedTake(let takeId, _, _) = source,
              let take = unassigned.first(where: { $0.id == takeId }) else {
            return nil
        }
        let peaks = peaksCache[take.id] ?? []
        let timeline = pianoCache[take.id] ?? .empty
        switch playbackState {
        case .playing(_, let pos, let dur):
            return NowPlaying(take: take, isPlaying: true, positionMs: pos, durationMs: dur > 0 ? dur : take.durationMs, peaks: peaks, pianoTimeline: timeline)
        case .paused(_, let pos, let dur):
            return NowPlaying(take: take, isPlaying: false, positionMs: pos, durationMs: dur > 0 ? dur : take.durationMs, peaks: peaks, pianoTimeline: timeline)
        case .loading:
            return NowPlaying(take: take, isPlaying: true, positionMs: 0, durationMs: take.durationMs, peaks: peaks, pianoTimeline: timeline)
        case .ended(_, let dur):
            return NowPlaying(take: take, isPlaying: false, positionMs: 0, durationMs: dur > 0 ? dur : take.durationMs, peaks: peaks, pianoTimeline: timeline)
        case .error(_, let error):
            playbackErrorMsg = "Playback failed for \"\(take.name)\": \(error.message)"
            return nil
        case .idle:
            return nil
        }
    }

    private func loadPeaks(for take: Take) {
        let hasPianoMidi = take.midi != nil || take.type == .piano || take.type == .voicePiano
        let cachedTimeline = pianoCache[take.id]
        if hasPianoMidi && (cachedTimeline == nil || cachedTimeline?.isEmpty == true) && loadingPianoIds.insert(take.id).inserted {
            let loader = pianoTimelineLoader
            Task { [weak self] in
                let timeline = await loader(take.id)
                guard let self else { return }
                self.pianoCache[take.id] = timeline
                self.loadingPianoIds.remove(take.id)
                self.recomputeState()
            }
        }

        guard let peaksPath = take.audio?.peaksPath else { return }
        if let cached = peaksCache[take.id], cached.contains(where: { $0 > 0.0005 }) {
            return
        }
        let loader = peaksLoader
        Task { [weak self] in
            let loaded = await loader(peaksPath)
            guard let self else { return }
            self.peaksCache[take.id] = loaded
            self.recomputeState()
        }
    }

    // MARK: - Song Actions

    public func toggleFavorite(songId: String) async {
        record(await songs.toggleFavorite(songId: songId))
    }

    public func dismissDisclosure() async {
        await settings.dismissFirstSaveDisclosure()
    }

    public func openSongOptions(_ song: Song) {
        sheet = .songOptions(song)
    }

    public func openRenameSong(_ song: Song) {
        sheet = .renameSong(song)
    }

    public func requestDeleteSong(_ song: Song) {
        sheet = .confirmDeleteSong(song)
    }

    public func renameSong(songId: String, name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        record(await songs.rename(songId: songId, name: trimmed))
        closeSheet()
    }

    public func toggleFinished(_ song: Song) async {
        record(await songs.setStatus(songId: song.id, status: SongStatusTransitions.toggleFinished(song.status)))
        closeSheet()
    }

    public func toggleArchived(_ song: Song) async {
        record(await songs.setStatus(songId: song.id, status: SongStatusTransitions.toggleArchived(song.status)))
        closeSheet()
    }

    public func deleteSong(songId: String) async {
        record(await songs.softDelete(songId: songId))
        closeSheet()
    }

    // MARK: - Unassigned Take Actions

    public func openUnfiledTakeOptions(_ take: Take) {
        sheet = .unfiledTakeOptions(take)
    }

    public func openAssignSheet(_ take: Take) async {
        let candidates = await songs.observeSongs(filter: .all).firstValue() ?? []
        sheet = .assignTake(take: take, songs: candidates)
    }

    public func openNewSongForTake(_ take: Take) {
        sheet = .newSongForTake(take)
    }

    public func openRenameUnfiledTake(_ take: Take) {
        sheet = .renameUnfiledTake(take)
    }

    public func requestDeleteTake(_ take: Take) {
        sheet = .confirmDeleteTake(take)
    }

    public func closeSheet() {
        flushStandaloneLyricsEdits()
        sheet = nil
    }

    public func renameUnfiledTake(takeId: String, name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            record(await takes.rename(takeId: takeId, name: trimmed))
        }
        closeSheet()
    }

    public func duplicateUnfiledTake(takeId: String) async {
        record(await takes.duplicate(takeId: takeId))
        closeSheet()
    }

    public func assignTake(takeId: String, songId: String) async {
        stopIfPlaying(takeId: takeId)
        record(await assignTakeToSong.invoke(takeId: takeId, songId: songId))
        closeSheet()
    }

    @discardableResult
    public func createSongForTake(name: String, takeId: String) async -> String? {
        stopIfPlaying(takeId: takeId)
        let result = await createSongFromTake.invoke(name: name, takeId: takeId)
        record(result)
        closeSheet()
        if case .success(let song) = result {
            return song.id
        }
        return nil
    }

    public func deleteTake(takeId: String) async {
        stopIfPlaying(takeId: takeId)
        record(await takes.softDelete(takeId: takeId))
        closeSheet()
    }

    public func enterTakeSelectionMode(initialTakeId: String? = nil) {
        if currentFilter != .all {
            currentFilter = .all
            observeSongsStream()
        }
        takeSelectionSet = initialTakeId.map { [$0] } ?? []
        sheet = nil
        recomputeState()
    }

    public func toggleTakeSelection(_ takeId: String) {
        guard var current = takeSelectionSet else { return }
        if current.contains(takeId) {
            current.remove(takeId)
        } else {
            current.insert(takeId)
        }
        takeSelectionSet = current
        recomputeState()
    }

    public func selectAllUnfiledTakes() {
        let visibleIds = Set(state.unassignedTakes.map(\.id))
        let current = takeSelectionSet ?? []
        if !visibleIds.isEmpty && visibleIds.isSubset(of: current) {
            takeSelectionSet = []
        } else {
            takeSelectionSet = visibleIds
        }
        recomputeState()
    }

    public func exitTakeSelectionMode() {
        takeSelectionSet = nil
        recomputeState()
    }

    public func requestDeleteSelectedTakes() {
        let selected = state.selectedTakeIds
        guard !selected.isEmpty else { return }
        let toDelete = state.unassignedTakes.filter { selected.contains($0.id) }
        guard !toDelete.isEmpty else { return }
        sheet = .confirmDeleteTakes(toDelete)
    }

    public func confirmDeleteSelectedTakes() async {
        let ids = takeSelectionSet ?? []
        if ids.isEmpty {
            takeSelectionSet = nil
            closeSheet()
            recomputeState()
            return
        }
        if let playingId = playback.currentState.sourceOrNull?.takeId, ids.contains(playingId) {
            playback.stop()
        }
        for id in ids {
            record(await takes.softDelete(takeId: id))
        }
        takeSelectionSet = nil
        closeSheet()
        recomputeState()
    }

    private func stopIfPlaying(takeId: String) {
        if playback.currentState.sourceOrNull?.takeId == takeId {
            playback.stop()
        }
    }

    // MARK: - Standalone Lyrics Actions

    public func observeStandaloneLyrics(documentId: String) -> AsyncStream<LyricsDocument?> {
        lyrics.observeDocumentById(documentId)
    }

    public func openUnfiledLyricsOptions(_ doc: LyricsDocument) {
        flushStandaloneLyricsEdits()
        sheet = .unfiledLyricsOptions(doc)
    }

    public func openStandaloneLyrics(documentId: String) {
        sheet = .editStandaloneLyrics(documentId: documentId)
    }

    public func openAssignLyricsSheet(_ doc: LyricsDocument) async {
        record(await lyrics.flushDrafts())
        let candidates = await songs.observeSongs(filter: .all).firstValue() ?? []
        sheet = .assignLyrics(document: doc, songs: candidates)
    }

    public func openNewSongForLyrics(_ doc: LyricsDocument) {
        flushStandaloneLyricsEdits()
        sheet = .newSongForLyrics(doc)
    }

    public func openRenameStandaloneLyrics(_ doc: LyricsDocument, returnToEditor: Bool = true) {
        flushStandaloneLyricsEdits()
        sheet = .renameStandaloneLyrics(document: doc, returnToEditor: returnToEditor)
    }

    public func requestDeleteStandaloneLyrics(_ doc: LyricsDocument) {
        sheet = .confirmDeleteStandaloneLyrics(doc)
    }

    public func assignLyrics(documentId: String, songId: String) async {
        record(await lyrics.flushDrafts())
        record(await assignLyricsToSong.invoke(documentId: documentId, songId: songId))
        closeSheet()
    }

    @discardableResult
    public func createSongForLyrics(name: String, documentId: String) async -> String? {
        record(await lyrics.flushDrafts())
        let result = await createSongFromLyrics.invoke(name: name, documentId: documentId)
        record(result)
        closeSheet()
        if case .success(let song) = result {
            return song.id
        }
        return nil
    }

    public func renameStandaloneLyrics(documentId: String, name: String, returnToEditor: Bool = true) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        record(await lyrics.renameDocument(documentId: documentId, name: trimmed))
        if returnToEditor {
            sheet = .editStandaloneLyrics(documentId: documentId)
        } else {
            closeSheet()
        }
    }

    public func deleteStandaloneLyrics(documentId: String) async {
        record(await lyrics.deleteDocument(documentId: documentId))
        closeSheet()
    }

    public func editStandaloneSection(sectionId: String, text: String) {
        lyrics.saveSectionDraft(sectionId: sectionId, bodyText: text)
        let repo = self.lyrics
        tasks.set(Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled, let self else { return }
            self.record(await repo.updateSectionText(sectionId: sectionId, bodyText: text))
        }, forKey: "standaloneLyricsAutosave")
    }

    public func flushStandaloneLyricsEdits() {
        tasks.cancel(forKey: "standaloneLyricsAutosave")
        let repo = self.lyrics
        Task { [weak self] in
            let res = await repo.flushDrafts()
            self?.record(res)
        }
    }

    public func insertStandaloneSection(documentId: String, tag: SectionTag = .verse, customLabel: String? = nil) async {
        record(await lyrics.flushDrafts())
        record(await lyrics.insertSectionInDocument(documentId: documentId, tag: tag, customLabel: customLabel, atIndex: nil))
    }

    public func retagStandaloneSection(sectionId: String, tag: SectionTag, customLabel: String? = nil) async {
        record(await lyrics.flushDrafts())
        record(await lyrics.updateSectionTag(sectionId: sectionId, tag: tag, customLabel: customLabel))
    }

    public func deleteStandaloneSection(sectionId: String) async {
        record(await lyrics.deleteSection(sectionId: sectionId))
    }

    // MARK: - Recovery Banner

    public func keepRecovered() async {
        guard case .prompt(let orphans) = recoveryState else { return }
        setRecoveryState(.restoring)
        var kept: [String] = []
        for orphan in orphans {
            if orphan.isNoise {
                _ = await recoverTake.discard(orphan)
            } else {
                let res = await recoverTake.keep(orphan)
                record(res)
                if case .success(let take) = res {
                    kept.append(take.id)
                }
            }
        }
        setRecoveryState(.restored(takeIds: kept))
    }

    public func requestDiscardRecovered() {
        if case .prompt(let orphans) = recoveryState {
            setRecoveryState(.discardConfirm(orphans: orphans))
        }
    }

    public func cancelDiscardRecovered() {
        if case .discardConfirm(let orphans) = recoveryState {
            setRecoveryState(.prompt(orphans: orphans))
        }
    }

    public func confirmDiscardRecovered() async {
        guard case .discardConfirm(let orphans) = recoveryState else { return }
        for orphan in orphans {
            record(await recoverTake.discard(orphan))
        }
        clearRecoveryState()
    }

    public func dismissRecovered() {
        clearRecoveryState()
    }

    private func setRecoveryState(_ next: LibraryRecoveryState) {
        recoveryState = next
        recoveryCoordinator?.setState(next)
    }

    private func clearRecoveryState() {
        recoveryState = .none
        recoveryCoordinator?.clear()
    }

    // MARK: - Import

    public func openImportSheet() {
        sheet = .importSheet(LibraryImportSheetState())
    }

    public func importFile(url: URL, displayName: String? = nil, mimeType: String? = nil) async {
        guard let importer else { return }
        let name = displayName ?? url.lastPathComponent
        sheet = .importSheet(LibraryImportSheetState(isBusy: true, statusTitle: "Importing…", statusBody: name))

        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let result = await importer.importFromURL(url, displayName: name, mimeType: mimeType, targetSongId: nil)
        applyImportResult(result, displayName: name)
    }

    public func importData(_ data: Data, displayName: String, mimeType: String? = nil) async {
        guard let importer else { return }
        sheet = .importSheet(LibraryImportSheetState(isBusy: true, statusTitle: "Importing…", statusBody: displayName))
        let result = await importer.importFromData(data, displayName: displayName, mimeType: mimeType, targetSongId: nil)
        applyImportResult(result, displayName: displayName)
    }

    private func applyImportResult(_ result: Result<ImportResult, DomainException>, displayName: String) {
        switch result {
        case .success(let imported):
            switch imported {
            case .songBundleImported(let songId, let songName, let takeCount, let sectionCount, let noteCount):
                var parts = ["\(takeCount) take\(takeCount == 1 ? "" : "s")"]
                if sectionCount > 0 {
                    parts.append("\(sectionCount) lyric section\(sectionCount == 1 ? "" : "s")")
                }
                if noteCount > 0 {
                    parts.append("\(noteCount) note\(noteCount == 1 ? "" : "s")")
                }
                sheet = .importSheet(LibraryImportSheetState(
                    isBusy: false,
                    statusTitle: "Imported \"\(songName)\"",
                    statusBody: parts.joined(separator: " · "),
                    importedSongId: songId
                ))
            case .takeImported(_, let takeName, _, _, _):
                sheet = .importSheet(LibraryImportSheetState(
                    isBusy: false,
                    statusTitle: "Imported take \"\(takeName)\"",
                    statusBody: "Saved to Unfiled takes at the top of your library."
                ))
            case .lyricsImported(_, let docName, _, let sectionCount):
                sheet = .importSheet(LibraryImportSheetState(
                    isBusy: false,
                    statusTitle: "Imported lyrics \"\(docName)\"",
                    statusBody: "\(sectionCount) section\(sectionCount == 1 ? "" : "s") saved to Unfiled lyrics."
                ))
            }
        case .failure(let error):
            sheet = .importSheet(LibraryImportSheetState(
                isBusy: false,
                statusTitle: "Import failed",
                statusBody: error.error.message.isEmpty ? "Could not read \"\(displayName)\"." : error.error.message,
                isError: true
            ))
        }
    }

    @discardableResult
    private func record<T>(_ result: Result<T, DomainException>) -> Result<T, DomainException> {
        if case .failure(let exception) = result {
            logger.error("LibraryStore", exception.error)
            lastError = exception.error
        }
        return result
    }
}

private actor RemindersSongMerger {
    private var active: [Song] = []
    private var archived: [Song] = []

    func updateActive(_ list: [Song]) -> [Song] {
        active = list
        return merged()
    }

    func updateArchived(_ list: [Song]) -> [Song] {
        archived = list
        return merged()
    }

    private func merged() -> [Song] {
        var seen = Set<String>()
        var out: [Song] = []
        for song in active + archived {
            if seen.insert(song.id).inserted {
                out.append(song)
            }
        }
        return out
    }
}
