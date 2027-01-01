#if canImport(AVFAudio)
import AVFAudio
#endif
import Foundation
import Observation
import SongPadModel
#if canImport(UIKit)
import UIKit
#endif

private final class SystemNoteMicrophonePermissionService: MicrophonePermissionServicing, @unchecked Sendable {
    func currentStatus() -> PermissionState {
        #if canImport(AVFAudio)
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            return .granted
        case .denied:
            return .permanentlyDenied
        case .undetermined:
            return .unknown
        @unknown default:
            return .unknown
        }
        #else
        return .unknown
        #endif
    }

    func requestPermission() async -> PermissionState {
        #if canImport(AVFAudio)
        if currentStatus() == .granted {
            return .granted
        }
        let granted = await AVAudioApplication.requestRecordPermission()
        return granted ? .granted : .permanentlyDenied
        #else
        return .denied
        #endif
    }

    @MainActor
    func openAppSettings() {
        #if canImport(UIKit) && !os(watchOS)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
        #endif
    }
}

@MainActor
@Observable
public final class SongDetailStore {
    public static let defaultAutosaveDebounceMs: UInt64 = 400

    @ObservationIgnored private let songs: any SongRepository
    @ObservationIgnored private let takes: any TakeRepository
    @ObservationIgnored private let lyricsRepo: any LyricsRepository
    @ObservationIgnored private let notesRepo: any NoteRepository
    @ObservationIgnored private let playback: any PlaybackController
    @ObservationIgnored private let renameTakeUseCase: RenameTakeUseCase
    @ObservationIgnored private let startRecording: StartRecordingUseCase
    @ObservationIgnored private let finalizeTake: FinalizeTakeUseCase
    @ObservationIgnored private let discardRecording: DiscardRecordingUseCase
    @ObservationIgnored private let peaksLoader: PeaksLoader
    @ObservationIgnored private let logger: any Logger
    @ObservationIgnored private let assignTakeToSong: AssignTakeToSongUseCase
    @ObservationIgnored private let importer: (any SongPadImporter)?
    @ObservationIgnored private let pianoTimelineLoader: PianoTimelineLoader
    @ObservationIgnored private let pianoSampler: (any PianoSamplerEngine)?
    @ObservationIgnored private let nudges: (any NudgeRepository)?
    @ObservationIgnored private let reminderScheduler: (any ReminderScheduler)?
    @ObservationIgnored private let clock: any Clock
    @ObservationIgnored private let fileStore: (any TakeFileStore)?
    @ObservationIgnored private let ids: any IdGenerator
    @ObservationIgnored private let permissionService: any MicrophonePermissionServicing
    @ObservationIgnored private let autosaveDebounceMs: UInt64

    @ObservationIgnored private let tasks = SongTaskBag()
    @ObservationIgnored private var pianoAuditionArmed = false
    @ObservationIgnored private var voiceNoteBusy = false
    @ObservationIgnored private var loadingPianoIds = Set<String>()
    @ObservationIgnored private var peaksCache: [String: [Float]] = [:]
    @ObservationIgnored private var pianoCache: [String: PianoNoteTimeline] = [:]

    // Internal reactive slices
    @ObservationIgnored private var boundSongId: String?
    @ObservationIgnored private var detailSlice: SongDetail?
    @ObservationIgnored private var detailLoaded = false
    @ObservationIgnored private var currentTab: SongDetailTab = .home
    @ObservationIgnored private var currentTakeFilter: TakeFilter = .all
    @ObservationIgnored private var playbackStateSlice: PlaybackState = .idle
    @ObservationIgnored private var lyricsUi: LyricsUi = .idle
    @ObservationIgnored private var notesUi: NotesUi = .idle
    @ObservationIgnored private var unavailableState: UnavailableTake?
    @ObservationIgnored private var takeSelectionSet: Set<String>?
    @ObservationIgnored private var reminderSummarySlice = ReminderSummary()

    private enum LyricsUi: Equatable {
        case idle
        case dirty(sectionId: String)
        case autosaved
        case inserting(atIndex: Int?)
    }

    private enum NotesUi: Equatable {
        case idle
        case composing(text: String, editingNoteId: String?, mediaUri: String?)
        case recording(text: String, session: CaptureSession)
        case invalid(text: String)
        case saved
    }

    private struct UnavailableTake: Equatable {
        let takeId: String
        let reason: String
    }

    // Public observable state
    public var playbackController: any PlaybackController { playback }
    public private(set) var state: SongDetailState = .loading
    public var dialog: SongDetailDialog?
    public var isMicrophonePermissionAlertPresented: Bool = false
    public private(set) var deniedVoiceNotePermission: PermissionState?
    public private(set) var recordingVoiceNote: Bool = false
    public private(set) var didDeleteSongCount: Int = 0
    public private(set) var lastError: (any DomainError)?

    public var selectedTab: SongDetailTab {
        get {
            if case .loaded(_, let tab, _, _, _, _, _, _, _, _, _) = state {
                return tab
            }
            return currentTab
        }
        set { selectTab(newValue) }
    }

    public var noteDraftText: String {
        get {
            if case .loaded(_, _, _, _, _, let notesState, _, _, _, _, _) = state {
                switch notesState {
                case .composing(_, let text, _),
                     .mediaAttached(_, let text, _),
                     .voiceRecording(_, let text),
                     .invalidEmpty(_, let text):
                    return text
                case .empty, .saved:
                    return ""
                }
            }
            return ""
        }
        set { updateDraftText(newValue) }
    }

    public init(
        songs: any SongRepository,
        takes: any TakeRepository,
        lyricsRepo: any LyricsRepository,
        notesRepo: any NoteRepository,
        playback: any PlaybackController,
        renameTakeUseCase: RenameTakeUseCase? = nil,
        startRecording: StartRecordingUseCase,
        finalizeTake: FinalizeTakeUseCase,
        discardRecording: DiscardRecordingUseCase,
        peaksLoader: @escaping PeaksLoader = { _ in [] },
        logger: any Logger = NoopLogger.shared,
        assignTakeToSong: AssignTakeToSongUseCase? = nil,
        importer: (any SongPadImporter)? = nil,
        pianoTimelineLoader: @escaping PianoTimelineLoader = { _ in .empty },
        pianoSampler: (any PianoSamplerEngine)? = nil,
        nudges: (any NudgeRepository)? = nil,
        reminderScheduler: (any ReminderScheduler)? = nil,
        clock: any Clock = SystemClock.shared,
        fileStore: (any TakeFileStore)? = nil,
        ids: any IdGenerator = UuidV7.shared,
        permissionService: (any MicrophonePermissionServicing)? = nil,
        autosaveDebounceMs: UInt64 = SongDetailStore.defaultAutosaveDebounceMs
    ) {
        self.songs = songs
        self.takes = takes
        self.lyricsRepo = lyricsRepo
        self.notesRepo = notesRepo
        self.playback = playback
        self.renameTakeUseCase = renameTakeUseCase ?? RenameTakeUseCase(takes: takes)
        self.startRecording = startRecording
        self.finalizeTake = finalizeTake
        self.discardRecording = discardRecording
        self.peaksLoader = peaksLoader
        self.logger = logger
        self.assignTakeToSong = assignTakeToSong ?? AssignTakeToSongUseCase(takes: takes, songs: songs)
        self.importer = importer
        self.pianoTimelineLoader = pianoTimelineLoader
        self.pianoSampler = pianoSampler
        self.nudges = nudges
        self.reminderScheduler = reminderScheduler
        self.clock = clock
        self.fileStore = fileStore
        self.ids = ids
        self.permissionService = permissionService ?? SystemNoteMicrophonePermissionService()
        self.autosaveDebounceMs = autosaveDebounceMs
        self.playbackStateSlice = playback.currentState

        startSharedObservers()
    }

    deinit {
        tasks.cancelAll()
    }

    private func startSharedObservers() {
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

        if let nudges {
            let clk = self.clock
            tasks.set(Task { [weak self] in
                for await list in nudges.observeHistory() {
                    guard !Task.isCancelled, let self else { break }
                    self.reminderSummarySlice = ReminderCodec.summarize(nudges: list, nowMillis: clk.nowMillis())
                    self.recomputeState()
                }
            }, forKey: "nudges")
        }
    }

    public func bind(id: String, initialTab: SongDetailTab = .home) {
        let lyrics = self.lyricsRepo
        Task { [weak self] in
            let res = await lyrics.flushDrafts()
            self?.record(res)
        }

        if boundSongId == id { return }
        boundSongId = id
        currentTab = initialTab
        takeSelectionSet = nil
        detailLoaded = false
        detailSlice = nil
        unavailableState = nil
        lyricsUi = .idle
        notesUi = .idle
        recordingVoiceNote = false
        state = .loading

        let songsRepo = self.songs
        tasks.set(Task { [weak self] in
            for await detail in songsRepo.observeSong(songId: id) {
                guard !Task.isCancelled, let self else { break }
                self.detailSlice = detail
                self.detailLoaded = true
                self.recomputeState()
            }
        }, forKey: "songDetail")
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
        guard detailLoaded else {
            if state != .loading { state = .loading }
            return
        }
        guard let detail = detailSlice else {
            if state != .notFound { state = .notFound }
            return
        }

        let filtered = detail.takes.filter { currentTakeFilter.takeType == nil || $0.type == currentTakeFilter.takeType }
        let visibleIds = Set(filtered.map(\.id))
        let inSelectionMode = takeSelectionSet != nil && currentTab == .takes && !filtered.isEmpty
        let selectedIds = inSelectionMode ? (takeSelectionSet ?? []).intersection(visibleIds) : []
        let np = nowPlayingFrom(detail: detail, playbackState: playbackStateSlice)
        let transcodingIds = Set(filtered.filter { $0.status == .transcoding }.map(\.id))

        let takeState: TakeListState
        if let unavailableState, filtered.contains(where: { $0.id == unavailableState.takeId }) {
            takeState = .unavailable(filter: currentTakeFilter, takes: filtered, takeId: unavailableState.takeId, reason: unavailableState.reason)
        } else if filtered.isEmpty {
            takeState = .empty(filter: currentTakeFilter)
        } else if !transcodingIds.isEmpty {
            takeState = .transcoding(filter: currentTakeFilter, takes: filtered, transcodingIds: transcodingIds, playing: np)
        } else if let np, filtered.contains(where: { $0.id == np.take.id }) {
            takeState = .playing(filter: currentTakeFilter, takes: filtered, playing: np)
        } else {
            takeState = .populated(filter: currentTakeFilter, takes: filtered)
        }

        let doc = detail.lyrics
        let lyricsState: LyricsState
        switch lyricsUi {
        case .inserting(let atIndex):
            lyricsState = .sectionInserting(document: doc, atIndex: atIndex)
        default:
            if doc == nil || doc?.sections.isEmpty == true {
                lyricsState = .empty
            } else if let doc {
                switch lyricsUi {
                case .dirty(let sectionId):
                    lyricsState = .editing(document: doc, dirtySectionId: sectionId)
                case .autosaved:
                    lyricsState = .autosaved(document: doc)
                case .idle, .inserting:
                    lyricsState = .editing(document: doc, dirtySectionId: nil)
                }
            } else {
                lyricsState = .empty
            }
        }

        let notesState: NotesState
        switch notesUi {
        case .composing(let text, let editingId, let mediaUri):
            if let mediaUri {
                notesState = .mediaAttached(notes: detail.notes, draftText: text, mediaUri: mediaUri)
            } else {
                notesState = .composing(notes: detail.notes, draftText: text, editingNoteId: editingId)
            }
        case .recording(let text, _):
            notesState = .voiceRecording(notes: detail.notes, draftText: text)
        case .invalid(let text):
            notesState = .invalidEmpty(notes: detail.notes, draftText: text)
        case .saved:
            notesState = .saved(notes: detail.notes)
        case .idle:
            notesState = detail.notes.isEmpty ? .empty(notes: []) : .saved(notes: detail.notes)
        }

        let activeSongReminder = reminderSummarySlice.reminders.first {
            $0.targetSongId == detail.song.id && $0.targetTakeId == nil && !$0.isRead
        }
        let activeTakeReminders = reminderSummarySlice.activeByTakeId.filter {
            $0.value.targetSongId == detail.song.id
        }

        let next: SongDetailState = .loaded(
            song: detail.song,
            tab: currentTab,
            activity: detail.recentActivity,
            takes: takeState,
            lyrics: lyricsState,
            notes: notesState,
            nowPlaying: np,
            isTakeSelectionMode: inSelectionMode,
            selectedTakeIds: selectedIds,
            activeSongReminder: activeSongReminder,
            activeTakeReminders: activeTakeReminders
        )
        if state != next {
            state = next
        }
    }

    // MARK: - Navigation & Tabs

    public func selectTab(_ tab: SongDetailTab) {
        if currentTab == .lyrics && tab != .lyrics {
            flushPendingLyricsEdits()
        }
        if tab != .takes {
            takeSelectionSet = nil
        }
        guard currentTab != tab else {
            recomputeState()
            return
        }
        currentTab = tab
        recomputeState()
    }

    public func setTakeFilter(_ filter: TakeFilter) {
        guard currentTakeFilter != filter else { return }
        currentTakeFilter = filter
        recomputeState()
    }

    public func showDialog(_ d: SongDetailDialog) {
        dialog = d
    }

    public func closeDialog() {
        dialog = nil
    }

    public func openMoveTakeDialog(_ take: Take) async {
        let currentId = boundSongId
        let allSongs = (await songs.observeSongs(filter: .all).firstValue() ?? []).filter { $0.id != currentId }
        dialog = .moveTake(take: take, songs: allSongs)
    }

    public func moveTake(takeId: String, targetSongId: String) async {
        let result = await assignTakeToSong.invoke(takeId: takeId, songId: targetSongId)
        record(result)
        if case .success = result {
            closeDialog()
        }
    }

    // MARK: - Import

    public func openImportDialog() {
        dialog = .importSheet(SongDetailImportSheetState())
    }

    public func importIntoSong(url: URL, displayName: String? = nil, mimeType: String? = nil) async {
        guard let importer, let currentSongId = boundSongId else { return }
        let name = displayName ?? url.lastPathComponent
        dialog = .importSheet(SongDetailImportSheetState(isBusy: true, statusTitle: "Importing…", statusBody: name))

        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let result = await importer.importFromURL(url, displayName: name, mimeType: mimeType, targetSongId: currentSongId)
        applyImportResult(result, displayName: name)
    }

    public func importIntoSongData(_ data: Data, displayName: String, mimeType: String? = nil) async {
        guard let importer, let currentSongId = boundSongId else { return }
        dialog = .importSheet(SongDetailImportSheetState(isBusy: true, statusTitle: "Importing…", statusBody: displayName))
        let result = await importer.importFromData(data, displayName: displayName, mimeType: mimeType, targetSongId: currentSongId)
        applyImportResult(result, displayName: displayName)
    }

    private func applyImportResult(_ result: Result<ImportResult, DomainException>, displayName: String) {
        switch result {
        case .success(let imported):
            switch imported {
            case .takeImported(_, let takeName, _, _, _):
                selectTab(.takes)
                dialog = .importSheet(SongDetailImportSheetState(
                    isBusy: false,
                    statusTitle: "Added take \"\(takeName)\"",
                    statusBody: "Imported into Takes for this song."
                ))
            case .lyricsImported(_, _, _, let sectionCount):
                selectTab(.lyrics)
                dialog = .importSheet(SongDetailImportSheetState(
                    isBusy: false,
                    statusTitle: "Imported lyrics",
                    statusBody: "Added \(sectionCount) section\(sectionCount == 1 ? "" : "s") to this song."
                ))
            case .songBundleImported(_, let songName, let takeCount, let sectionCount, _):
                dialog = .importSheet(SongDetailImportSheetState(
                    isBusy: false,
                    statusTitle: "Imported song \"\(songName)\"",
                    statusBody: "Added to your Songs library (\(takeCount) takes, \(sectionCount) lyric sections)."
                ))
            }
        case .failure(let error):
            dialog = .importSheet(SongDetailImportSheetState(
                isBusy: false,
                statusTitle: "Import failed",
                statusBody: error.error.message.isEmpty ? "Could not read \"\(displayName)\"." : error.error.message,
                isError: true
            ))
        }
    }

    // MARK: - Song Actions

    public func toggleFinished() async {
        guard case .loaded(let song, _, _, _, _, _, _, _, _, _, _) = state else { return }
        record(await songs.setStatus(songId: song.id, status: SongStatusTransitions.toggleFinished(song.status)))
    }

    public func toggleArchived() async {
        guard case .loaded(let song, _, _, _, _, _, _, _, _, _, _) = state else { return }
        record(await songs.setStatus(songId: song.id, status: SongStatusTransitions.toggleArchived(song.status)))
    }

    public func toggleFavorite() async {
        guard case .loaded(let song, _, _, _, _, _, _, _, _, _, _) = state else { return }
        record(await songs.toggleFavorite(songId: song.id))
    }

    public func renameSong(_ name: String) async {
        guard case .loaded(let song, _, _, _, _, _, _, _, _, _, _) = state else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        record(await songs.rename(songId: song.id, name: trimmed))
        closeDialog()
    }

    public func deleteSong() async {
        guard let id = boundSongId else { return }
        stopIfPlayingSong()
        let result = await songs.softDelete(songId: id)
        record(result)
        if case .success = result {
            didDeleteSongCount += 1
        }
        closeDialog()
    }

    // MARK: - Reminders

    public func setReminder(preset: ReminderPreset, targetTake: Take? = nil) async {
        guard let nudges, case .loaded(let song, _, _, _, _, _, _, _, _, _, _) = state else { return }
        let targetSongId = song.id
        let targetTakeId = targetTake?.id
        await clearRemindersForTargetInternal(repo: nudges, songId: targetSongId, takeId: targetTakeId)

        let now = clock.nowMillis()
        let dueAtMillis = now + preset.offsetMillis
        let targetName = targetTake?.name ?? song.name
        let title = "Reminder: \"\(targetName)\""
        let message: String
        switch preset {
        case .laterToday: message = "Come back to this later today."
        case .tomorrow: message = "Revisit this tomorrow."
        case .in3Days: message = "Revisit this in 3 days."
        }
        let candidate = NudgeCandidate(
            kind: .userReminder,
            targetSongId: targetSongId,
            targetTakeId: targetTakeId,
            songName: song.name
        )
        let encoded = ReminderCodec.encodeBody(dueAtMillis: dueAtMillis, preset: preset, message: message)
        let result = await nudges.record(candidate: candidate, title: title, body: encoded)
        record(result)
        if case .success(let recorded) = result {
            let item = ReminderCodec.toReminderItem(nudge: recorded, nowMillis: now)
            reminderScheduler?.schedule(item)
        }
        closeDialog()
    }

    public func clearReminder(targetTake: Take? = nil) async {
        guard let nudges, let targetSongId = boundSongId else { return }
        await clearRemindersForTargetInternal(repo: nudges, songId: targetSongId, takeId: targetTake?.id)
        closeDialog()
    }

    private func clearRemindersForTargetInternal(repo: any NudgeRepository, songId: String, takeId: String?) async {
        let history = await repo.observeHistory().firstValue() ?? []
        let matching = history.filter { n in
            !n.meta.deleted && !n.isRead && n.targetSongId == songId && n.targetTakeId == takeId
        }
        for n in matching {
            record(await repo.markRead(nudgeId: n.id))
            reminderScheduler?.cancel(reminderId: n.id)
        }
        reminderScheduler?.cancelForTarget(songId: songId, takeId: takeId)
    }

    // MARK: - Takes & Playback

    public func play(_ take: Take) {
        guard let audio = take.audio else {
            unavailableState = UnavailableTake(takeId: take.id, reason: "No audio file for this take.")
            recomputeState()
            return
        }
        guard take.isPlayable else {
            unavailableState = UnavailableTake(takeId: take.id, reason: "This take isn't available.")
            recomputeState()
            return
        }
        unavailableState = nil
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

    public func pause() {
        playback.pause()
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

    public func savePianoNotesToSongNotes(take: Take, timeline: PianoNoteTimeline) async {
        guard let songId = boundSongId else { return }
        let body = timeline.formatForSongNote(takeName: take.name)
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let draft = NoteDraft(songId: songId, bodyText: body, takeRefId: take.id)
        record(await notesRepo.create(draft: draft))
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

    public func renameTake(takeId: String, name: String) async {
        record(await renameTakeUseCase.invoke(takeId: takeId, name: name))
        closeDialog()
    }

    public func duplicateTake(takeId: String) async {
        record(await takes.duplicate(takeId: takeId))
        closeDialog()
    }

    public func deleteTake(takeId: String) async {
        if playback.currentState.sourceOrNull?.takeId == takeId {
            playback.stop()
        }
        record(await takes.softDelete(takeId: takeId))
        closeDialog()
    }

    public func enterTakeSelectionMode(initialTakeId: String? = nil) {
        currentTab = .takes
        takeSelectionSet = initialTakeId.map { [$0] } ?? []
        closeDialog()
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

    public func selectAllVisibleTakes() {
        guard case .loaded(_, _, _, let takesState, _, _, _, _, _, _, _) = state else { return }
        let visibleIds = Set(takesState.takesOrEmpty.map(\.id))
        let current = takeSelectionSet ?? []
        if !visibleIds.isEmpty && visibleIds.isSubset(of: current) {
            takeSelectionSet = []
        } else {
            takeSelectionSet = visibleIds
        }
        recomputeState()
    }

    public func clearTakeSelection() {
        if takeSelectionSet != nil {
            takeSelectionSet = []
            recomputeState()
        }
    }

    public func exitTakeSelectionMode() {
        takeSelectionSet = nil
        recomputeState()
    }

    public func requestDeleteSelectedTakes() {
        guard case .loaded(_, _, _, let takesState, _, _, _, _, let selected, _, _) = state else { return }
        guard !selected.isEmpty else { return }
        let toDelete = takesState.takesOrEmpty.filter { selected.contains($0.id) }
        guard !toDelete.isEmpty else { return }
        dialog = .confirmDeleteTakes(toDelete)
    }

    public func confirmDeleteSelectedTakes() async {
        let ids = takeSelectionSet ?? []
        if ids.isEmpty {
            takeSelectionSet = nil
            closeDialog()
            recomputeState()
            return
        }
        if let playingId = playback.currentState.sourceOrNull?.takeId, ids.contains(playingId) {
            playback.stop()
        }
        if let unavailableId = unavailableState?.takeId, ids.contains(unavailableId) {
            unavailableState = nil
        }
        for id in ids {
            record(await takes.softDelete(takeId: id))
        }
        takeSelectionSet = nil
        closeDialog()
        recomputeState()
    }

    // MARK: - Lyrics

    public func beginInsertSection(atIndex: Int? = nil) {
        lyricsUi = .inserting(atIndex: atIndex)
        recomputeState()
    }

    public func cancelInsertSection() {
        lyricsUi = .idle
        recomputeState()
    }

    public func insertSection(tag: SectionTag, customLabel: String? = nil) async {
        guard let id = boundSongId else { return }
        let atIndex: Int? = if case .inserting(let idx) = lyricsUi { idx } else { nil }
        record(await lyricsRepo.flushDrafts())
        record(await lyricsRepo.insertSection(songId: id, tag: tag, customLabel: customLabel, atIndex: atIndex))
        lyricsUi = .idle
        recomputeState()
    }

    public func retagSection(sectionId: String, tag: SectionTag, customLabel: String? = nil) async {
        record(await lyricsRepo.flushDrafts())
        record(await lyricsRepo.updateSectionTag(sectionId: sectionId, tag: tag, customLabel: customLabel))
        closeDialog()
    }

    public func editSection(sectionId: String, text: String) {
        lyricsRepo.saveSectionDraft(sectionId: sectionId, bodyText: text)
        lyricsUi = .dirty(sectionId: sectionId)
        recomputeState()

        let delayNs = autosaveDebounceMs * 1_000_000
        let repo = self.lyricsRepo
        tasks.set(Task { [weak self] in
            if delayNs > 0 {
                try? await Task.sleep(nanoseconds: delayNs)
            }
            guard !Task.isCancelled, let self else { return }
            let result = await repo.updateSectionText(sectionId: sectionId, bodyText: text)
            self.record(result)
            if case .success = result {
                self.lyricsUi = .autosaved
                self.recomputeState()
            }
        }, forKey: "lyricsAutosave")
    }

    public func flushSectionEdit(sectionId: String, text: String) async {
        lyricsRepo.saveSectionDraft(sectionId: sectionId, bodyText: text)
        tasks.cancel(forKey: "lyricsAutosave")
        let result = await lyricsRepo.updateSectionText(sectionId: sectionId, bodyText: text)
        record(result)
        if case .success = result {
            lyricsUi = .autosaved
            recomputeState()
        }
    }

    public func flushPendingLyricsEdits() {
        tasks.cancel(forKey: "lyricsAutosave")
        let repo = self.lyricsRepo
        Task { [weak self] in
            let result = await repo.flushDrafts()
            guard let self else { return }
            self.record(result)
            if case .success = result, case .dirty = self.lyricsUi {
                self.lyricsUi = .autosaved
                self.recomputeState()
            }
        }
    }

    public func moveSection(sectionId: String, toIndex: Int) async {
        record(await lyricsRepo.flushDrafts())
        record(await lyricsRepo.moveSection(sectionId: sectionId, toIndex: toIndex))
    }

    public func deleteSection(sectionId: String) async {
        record(await lyricsRepo.deleteSection(sectionId: sectionId))
        closeDialog()
    }

    // MARK: - Notes

    public func composeNote(_ text: String, editingNoteId: String? = nil) {
        cleanupStagedMediaIfNeeded()
        notesUi = .composing(text: text, editingNoteId: editingNoteId, mediaUri: nil)
        recomputeState()
    }

    public func updateDraftText(_ text: String) {
        switch notesUi {
        case .composing(_, let editingId, let mediaUri):
            notesUi = .composing(text: text, editingNoteId: editingId, mediaUri: mediaUri)
        case .recording(_, let session):
            notesUi = .recording(text: text, session: session)
        case .invalid, .idle, .saved:
            notesUi = .composing(text: text, editingNoteId: nil, mediaUri: nil)
        }
        recomputeState()
    }

    public func cancelNote() {
        cleanupStagedMediaIfNeeded()
        notesUi = .idle
        recomputeState()
    }

    public func attachMedia(_ uri: String) {
        guard case .composing(let text, let editingId, _) = notesUi, editingId == nil else { return }
        cleanupStagedMediaIfNeeded()
        notesUi = .composing(text: text, editingNoteId: nil, mediaUri: uri)
        recomputeState()
    }

    /// Writes `PhotosPicker` image bytes to a staged file (later relocated to `notes/{noteId}/image.jpg` on save).
    public func attachMediaData(_ data: Data) {
        if case .idle = notesUi {
            notesUi = .composing(text: "", editingNoteId: nil, mediaUri: nil)
        } else if case .saved = notesUi {
            notesUi = .composing(text: "", editingNoteId: nil, mediaUri: nil)
        } else if case .invalid(let text) = notesUi {
            notesUi = .composing(text: text, editingNoteId: nil, mediaUri: nil)
        }
        guard case .composing(let text, let editingId, _) = notesUi, editingId == nil else { return }
        guard let fileStore else { return }

        cleanupStagedMediaIfNeeded()
        let jpegData = Self.encodeJpegIfPossible(data)
        let stagedName = "note_staged_\(ids.newId()).jpg"
        let relPath = "\(TakePaths.tmpDir)/\(stagedName)"
        _ = fileStore.tmpDir()
        let destURL = fileStore.fileURL(for: relPath)
        do {
            try jpegData.write(to: destURL, options: .atomic)
            notesUi = .composing(text: text, editingNoteId: nil, mediaUri: relPath)
            recomputeState()
        } catch {
            logger.e("SongDetailStore", "Failed staging note image", error: error)
        }
    }

    public func removeMedia() {
        cleanupStagedMediaIfNeeded()
        if case .composing(let text, let editingId, _) = notesUi {
            notesUi = .composing(text: text, editingNoteId: editingId, mediaUri: nil)
            recomputeState()
        }
    }

    public func resolveNoteImageURL(for note: Note) -> URL? {
        guard let fileStore else {
            return note.mediaUri.flatMap { URL(string: $0) }
        }
        let canonical = TakePaths.noteImage(note.id)
        if fileStore.exists(canonical) {
            return fileStore.fileURL(for: canonical)
        }
        if let mediaUri = note.mediaUri {
            if fileStore.exists(mediaUri) {
                return fileStore.fileURL(for: mediaUri)
            }
            return URL(string: mediaUri)
        }
        return nil
    }

    public func resolveStagedImageURL(for mediaUri: String) -> URL? {
        if let fileStore, fileStore.exists(mediaUri) {
            return fileStore.fileURL(for: mediaUri)
        }
        return URL(string: mediaUri)
    }

    public func openMicrophoneSettings() {
        permissionService.openAppSettings()
        dismissVoiceNotePermissionAlert()
    }

    public func dismissVoiceNotePermissionAlert() {
        isMicrophonePermissionAlertPresented = false
        deniedVoiceNotePermission = nil
    }

    public func beginVoiceNote() async {
        guard let id = boundSongId else { return }
        if case .idle = notesUi {
            notesUi = .composing(text: "", editingNoteId: nil, mediaUri: nil)
        } else if case .saved = notesUi {
            notesUi = .composing(text: "", editingNoteId: nil, mediaUri: nil)
        } else if case .invalid(let text) = notesUi {
            notesUi = .composing(text: text, editingNoteId: nil, mediaUri: nil)
        }
        guard case .composing(let text, let editingId, _) = notesUi, editingId == nil else { return }

        var status = permissionService.currentStatus()
        if status == .unknown || status == .denied || status == .needsRationale {
            status = await permissionService.requestPermission()
        }
        guard status == .granted else {
            lastError = CaptureError.permissionDenied
            deniedVoiceNotePermission = status
            isMicrophonePermissionAlertPresented = true
            recomputeState()
            return
        }

        deniedVoiceNotePermission = nil
        isMicrophonePermissionAlertPresented = false
        let result = await startRecording.invoke(type: .voice, songId: id)
        record(result)
        if case .success(let session) = result {
            cleanupStagedMediaIfNeeded()
            notesUi = .recording(text: text, session: session)
            recordingVoiceNote = true
            recomputeState()
        }
    }

    public func cancelVoiceNote() async {
        guard case .recording(let text, _) = notesUi, !voiceNoteBusy else { return }
        voiceNoteBusy = true
        defer { voiceNoteBusy = false }
        record(await discardRecording.invoke())
        recordingVoiceNote = false
        notesUi = .composing(text: text, editingNoteId: nil, mediaUri: nil)
        recomputeState()
    }

    public func stopVoiceNote() async {
        guard case .recording(let text, let session) = notesUi, !voiceNoteBusy else { return }
        voiceNoteBusy = true
        defer { voiceNoteBusy = false }
        let result = await finalizeTake.invoke(session: session, takeName: "Voice note", newSongName: nil)
        record(result)
        recordingVoiceNote = false
        switch result {
        case .success(let take):
            await createNote(text: text, mediaUri: nil, voiceTakeId: take.id)
        case .failure:
            notesUi = .composing(text: text, editingNoteId: nil, mediaUri: nil)
            recomputeState()
        }
    }

    public func saveNote() async {
        guard case .composing(let text, let editingId, let mediaUri) = notesUi else { return }
        if let editingId {
            await updateNoteText(noteId: editingId, text: text)
        } else {
            await createNote(text: text, mediaUri: mediaUri, voiceTakeId: nil)
        }
    }

    public func deleteNote(noteId: String) async {
        record(await notesRepo.softDelete(noteId: noteId))
        closeDialog()
    }

    private func createNote(text: String, mediaUri: String?, voiceTakeId: String?) async {
        guard let songId = boundSongId else { return }
        let (sectionRefId, takeRefId) = resolveMentions(in: text)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        let isStagedImage = mediaUri?.hasPrefix("\(TakePaths.tmpDir)/") == true
        let preallocatedNoteId = isStagedImage ? ids.newId() : nil
        let persistedMediaUri: String? = if let preallocatedNoteId {
            TakePaths.noteImage(preallocatedNoteId)
        } else {
            mediaUri
        }

        let draft = NoteDraft(
            id: preallocatedNoteId,
            songId: songId,
            bodyText: trimmed,
            voiceTakeId: voiceTakeId,
            mediaUri: persistedMediaUri,
            sectionRefId: sectionRefId,
            takeRefId: takeRefId
        )
        if NoteValidation.validate(draft) != nil {
            notesUi = .invalid(text: text)
            recomputeState()
            return
        }

        var movedCanonicalURL: URL?
        if isStagedImage,
           let mediaUri,
           let preallocatedNoteId,
           let fileStore,
           fileStore.exists(mediaUri) {
            let stagedURL = fileStore.fileURL(for: mediaUri)
            _ = fileStore.noteDir(noteId: preallocatedNoteId)
            let canonicalURL = fileStore.fileURL(for: TakePaths.noteImage(preallocatedNoteId))
            do {
                if FileManager.default.fileExists(atPath: canonicalURL.path) {
                    try FileManager.default.removeItem(at: canonicalURL)
                }
                try FileManager.default.moveItem(at: stagedURL, to: canonicalURL)
                movedCanonicalURL = canonicalURL
            } catch {
                logger.e("SongDetailStore", "Failed committing staged note image", error: error)
            }
        }

        let result = await notesRepo.create(draft: draft)
        record(result)
        switch result {
        case .success:
            if isStagedImage, let mediaUri, let fileStore, fileStore.exists(mediaUri) {
                try? FileManager.default.removeItem(at: fileStore.fileURL(for: mediaUri))
            }
            notesUi = .saved
            recomputeState()
        case .failure:
            if let movedCanonicalURL {
                try? FileManager.default.removeItem(at: movedCanonicalURL)
            }
            if isStagedImage, let mediaUri, let fileStore, fileStore.exists(mediaUri) {
                try? FileManager.default.removeItem(at: fileStore.fileURL(for: mediaUri))
            }
            if isStagedImage {
                notesUi = .composing(text: text, editingNoteId: nil, mediaUri: nil)
                recomputeState()
            }
        }
    }

    private func updateNoteText(noteId: String, text: String) async {
        let result = await notesRepo.update(noteId: noteId, bodyText: text.trimmingCharacters(in: .whitespacesAndNewlines))
        record(result)
        switch result {
        case .success:
            notesUi = .saved
        case .failure:
            notesUi = .invalid(text: text)
        }
        recomputeState()
    }

    private func resolveMentions(in text: String) -> (sectionRefId: String?, takeRefId: String?) {
        guard let detail = detailSlice else { return (nil, nil) }
        let tokens = NoteValidation.mentions(in: text)
        var sectionId: String?
        for token in tokens {
            if let match = detail.lyrics?.sections.first(where: { $0.displayLabel.caseInsensitiveCompare(token) == .orderedSame }) {
                sectionId = match.id
                break
            }
        }
        var takeId: String?
        for token in tokens {
            if let match = detail.takes.first(where: { $0.name.caseInsensitiveCompare(token) == .orderedSame }) {
                takeId = match.id
                break
            }
        }
        return (sectionId, takeId)
    }

    private func cleanupStagedMediaIfNeeded() {
        guard case .composing(_, _, let mediaUri?) = notesUi,
              let fileStore,
              mediaUri.hasPrefix("\(TakePaths.tmpDir)/"),
              fileStore.exists(mediaUri) else {
            return
        }
        try? FileManager.default.removeItem(at: fileStore.fileURL(for: mediaUri))
    }

    private static func encodeJpegIfPossible(_ data: Data) -> Data {
        #if canImport(UIKit)
        if let image = UIImage(data: data), let jpeg = image.jpegData(compressionQuality: 0.85) {
            return jpeg
        }
        #endif
        return data
    }

    // MARK: - Playback Helpers

    private func nowPlayingFrom(detail: SongDetail, playbackState: PlaybackState) -> NowPlaying? {
        guard let source = playbackState.sourceOrNull,
              case .committedTake(let takeId, _, _) = source,
              let take = detail.takes.first(where: { $0.id == takeId }) else {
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
            unavailableState = UnavailableTake(takeId: take.id, reason: error.message)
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

    private func stopIfPlayingSong() {
        guard let playingId = playback.currentState.sourceOrNull?.takeId else { return }
        if detailSlice?.takes.contains(where: { $0.id == playingId }) == true {
            playback.stop()
        }
    }

    @discardableResult
    private func record<T>(_ result: Result<T, DomainException>) -> Result<T, DomainException> {
        if case .failure(let exception) = result {
            logger.error("SongDetailStore", exception.error)
            lastError = exception.error
        }
        return result
    }
}
