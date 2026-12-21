package com.songpad.feature.song.library

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.songpad.core.audio.recovery.AudioRecoveryManager
import com.songpad.core.model.audio.PlaybackController
import com.songpad.core.model.audio.PlaybackSource
import com.songpad.core.model.audio.PlaybackState
import com.songpad.core.model.data.LyricsRepository
import com.songpad.core.model.data.NudgeRepository
import com.songpad.core.model.data.SearchEngine
import com.songpad.core.model.data.SearchResults
import com.songpad.core.model.data.SettingsRepository
import com.songpad.core.model.data.SongRepository
import com.songpad.core.model.data.TakeRepository
import com.songpad.core.model.error.DomainError
import com.songpad.core.model.error.domainError
import com.songpad.core.model.export.ImportResult
import com.songpad.core.model.export.SongPadImporter
import com.songpad.core.model.logging.Logger
import com.songpad.core.model.lyrics.LyricsDocument
import com.songpad.core.model.lyrics.SectionTag
import com.songpad.core.model.midi.PianoNoteTimeline
import com.songpad.core.model.nudge.NudgeKind
import com.songpad.core.model.piano.PianoSamplerEngine
import com.songpad.core.model.song.Song
import com.songpad.core.model.song.SongFilter
import com.songpad.core.model.song.SongStatusTransitions
import com.songpad.core.model.state.QualityDisclosureState
import com.songpad.core.model.take.QualityMode
import com.songpad.core.model.take.Take
import com.songpad.core.model.take.TakeType
import com.songpad.core.model.usecase.AssignLyricsToSongUseCase
import com.songpad.core.model.usecase.AssignTakeToSongUseCase
import com.songpad.core.model.usecase.CreateSongFromLyricsUseCase
import com.songpad.core.model.usecase.CreateSongFromTakeUseCase
import com.songpad.core.model.usecase.RecoverTakeUseCase
import com.songpad.feature.song.detail.NowPlaying
import com.songpad.feature.song.detail.PeaksLoader
import com.songpad.feature.song.detail.PianoTimelineLoader
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.InputStream
import javax.inject.Inject

@OptIn(ExperimentalCoroutinesApi::class, FlowPreview::class)
@HiltViewModel
class LibraryViewModel @Inject constructor(
    private val songs: SongRepository,
    private val takes: TakeRepository,
    private val settings: SettingsRepository,
    private val createSongFromTake: CreateSongFromTakeUseCase,
    private val assignTakeToSong: AssignTakeToSongUseCase,
    private val recoveryManager: AudioRecoveryManager,
    private val recoverTake: RecoverTakeUseCase,
    private val playback: PlaybackController,
    private val peaksLoader: PeaksLoader,
    private val logger: Logger,
    private val searchEngine: SearchEngine,
    private val lyrics: LyricsRepository,
    private val createSongFromLyrics: CreateSongFromLyricsUseCase,
    private val assignLyricsToSong: AssignLyricsToSongUseCase,
    private val nudges: NudgeRepository,
    private val importer: SongPadImporter? = null,
    private val pianoTimelineLoader: PianoTimelineLoader = PianoTimelineLoader { PianoNoteTimeline.EMPTY },
    private val pianoSampler: PianoSamplerEngine? = null,
) : ViewModel() {

    private var pianoAuditionArmed = false
    private val filter = MutableStateFlow(LibraryFilter.ALL)
    private val sortOrder = MutableStateFlow(LibrarySortOrder.LAST_UPDATED)
    private val peaksCache = HashMap<String, FloatArray>()
    private val pianoCache = HashMap<String, PianoNoteTimeline>()
    private val loadingPianoIds = HashSet<String>()
    private val peaksVersion = MutableStateFlow(0)
    private val playbackErrorMsg = MutableStateFlow<String?>(null)
    private val takeSelection = MutableStateFlow<Set<String>?>(null)

    private val _searchQuery = MutableStateFlow("")
    val searchQuery: StateFlow<String> = _searchQuery.asStateFlow()

    val searchResults: StateFlow<SearchResults?> = _searchQuery
        .debounce(150L)
        .flatMapLatest { q ->
            val trimmed = q.trim()
            if (trimmed.isEmpty()) {
                flowOf(null)
            } else {
                searchEngine.searchGlobal(trimmed).map<SearchResults, SearchResults?> { it }.catch { emit(SearchResults.EMPTY) }
            }
        }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    private val _sheet = MutableStateFlow<LibrarySheet>(LibrarySheet.None)
    val sheet: StateFlow<LibrarySheet> = _sheet.asStateFlow()

    private val _errors = MutableSharedFlow<DomainError>(extraBufferCapacity = 4)
    val errors: SharedFlow<DomainError> = _errors.asSharedFlow()

    private val disclosure = combine(settings.hasSavedFirstTake, settings.firstSaveDisclosureDismissed, settings.qualityMode) { saved, dismissed, mode ->
        if (saved && !dismissed && mode == QualityMode.STANDARD) QualityDisclosureState.FirstSaveDisclosure(mode.label()) else QualityDisclosureState.Hidden
    }

    val recoveryState: StateFlow<AudioRecoveryManager.RecoveryState> = recoveryManager.state

    private val activeReminderSongIds: Flow<Set<String>> = nudges.observeHistory().map { list ->
        list.filter { it.kind == NudgeKind.USER_REMINDER && !it.isRead && it.targetSongId != null }
            .mapNotNullTo(HashSet()) { it.targetSongId }
    }

    val state: StateFlow<LibraryState> = combine(
        combine(
            combine(filter, sortOrder, activeReminderSongIds) { f, order, reminderIds ->
                Triple(f, order, reminderIds)
            }.flatMapLatest { (f, order, reminderIds) ->
                val songsFlow = when (val songFilter = f.toSongFilterOrNull()) {
                    null -> combine(
                        songs.observeSongs(SongFilter.ALL),
                        songs.observeSongs(SongFilter.ARCHIVED),
                    ) { active, archived ->
                        (active + archived).distinctBy { it.id }.filter { it.id in reminderIds }
                    }
                    else -> songs.observeSongs(songFilter)
                }
                combine(songsFlow, takes.observeUnassigned(), lyrics.observeUnassigned()) { s, t, l ->
                    FilterSlice(f, order, reminderIds, s.sortedByOrder(order), t, l)
                }
            },
            playback.state, peaksVersion,
        ) { slice, p, _ -> slice to p },
        disclosure,
        playbackErrorMsg,
        takeSelection,
    ) { (slice, p), disc, errMsg, sel ->
        val nowPlaying = nowPlayingFrom(slice.unassignedTakes, p)
        val resolvedError = errMsg ?: (p as? PlaybackState.Error)?.let { errState ->
            val failedTake = slice.unassignedTakes.firstOrNull { it.id == errState.source?.takeId }
            if (failedTake != null) {
                "Playback failed for \"${failedTake.name}\": ${errState.error.message}"
            } else null
        }
        val validUnassignedIds = slice.unassignedTakes.mapTo(HashSet()) { it.id }
        val inSelectionMode = sel != null && slice.filter == LibraryFilter.ALL && slice.unassignedTakes.isNotEmpty()
        val selectedIds = if (inSelectionMode) sel!!.intersect(validUnassignedIds) else emptySet()
        when {
            slice.filter != LibraryFilter.ALL -> LibraryState.Filtered(
                filter = slice.filter,
                songs = slice.songs,
                unassignedTakes = slice.unassignedTakes,
                disclosure = disc,
                nowPlaying = nowPlaying,
                unassignedLyrics = slice.unassignedLyrics,
                playbackError = resolvedError,
                isTakeSelectionMode = inSelectionMode,
                selectedTakeIds = selectedIds,
                sortOrder = slice.sortOrder,
                activeReminderSongIds = slice.activeReminderSongIds,
            )
            slice.songs.isEmpty() && slice.unassignedTakes.isEmpty() && slice.unassignedLyrics.isEmpty() -> LibraryState.EmptyLibrary(
                disclosure = disc,
                playbackError = resolvedError,
                sortOrder = slice.sortOrder,
            )
            else -> LibraryState.Populated(
                songs = slice.songs,
                unassignedTakes = slice.unassignedTakes,
                disclosure = disc,
                nowPlaying = nowPlaying,
                unassignedLyrics = slice.unassignedLyrics,
                playbackError = resolvedError,
                isTakeSelectionMode = inSelectionMode,
                selectedTakeIds = selectedIds,
                sortOrder = slice.sortOrder,
                activeReminderSongIds = slice.activeReminderSongIds,
            )
        }
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), LibraryState.Loading())

    private data class FilterSlice(
        val filter: LibraryFilter,
        val sortOrder: LibrarySortOrder,
        val activeReminderSongIds: Set<String>,
        val songs: List<Song>,
        val unassignedTakes: List<Take>,
        val unassignedLyrics: List<LyricsDocument>,
    )

    private fun List<Song>.sortedByOrder(order: LibrarySortOrder): List<Song> = when (order) {
        LibrarySortOrder.LAST_UPDATED -> sortedByDescending { it.updatedAt }
        LibrarySortOrder.DATE_CREATED -> sortedByDescending { it.createdAt }
        LibrarySortOrder.TITLE_AZ -> sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.name })
    }

    fun setFilter(f: LibraryFilter) {
        if (f != LibraryFilter.ALL) {
            takeSelection.value = null
        }
        filter.value = f
    }

    fun setFilter(f: SongFilter) = setFilter(LibraryFilter.fromSongFilter(f))

    fun openSortSheet() { _sheet.value = LibrarySheet.SortOptions }

    fun setSortOrder(order: LibrarySortOrder) {
        sortOrder.value = order
        if (_sheet.value is LibrarySheet.SortOptions) {
            _sheet.value = LibrarySheet.None
        }
    }
    fun setSearchQuery(q: String) { _searchQuery.value = q }
    fun clearSearch() { _searchQuery.value = "" }

    // ── Playback of unassigned takes (§7.6 unified playback — Library is their only playback context) ──
    fun play(take: Take) {
        val audio = take.audio ?: run {
            playbackErrorMsg.value = "Playback failed for \"${take.name}\": audio file is missing."
            return
        }
        if (!take.isPlayable) {
            playbackErrorMsg.value = "Playback failed for \"${take.name}\": take is not available."
            return
        }
        playbackErrorMsg.value = null
        loadPeaks(take)
        val current = playback.state.value
        if (current.sourceOrNull?.takeId == take.id && current is PlaybackState.Paused) { playback.play(current.source); return }
        playback.play(PlaybackSource.CommittedTake(take.id, audio.relativePath, audio.mimeType))
    }

    fun ensureTakePlaybackAssetsLoaded(take: Take) {
        loadPeaks(take)
    }

    fun togglePlayPause(take: Take) {
        val current = playback.state.value
        if (current is PlaybackState.Playing && current.source.takeId == take.id) playback.pause() else play(take)
    }

    fun seekTo(fraction: Float) {
        val s = playback.state.value
        val duration = when (s) { is PlaybackState.Playing -> s.durationMs; is PlaybackState.Paused -> s.durationMs; else -> return }
        playback.seekTo((fraction.coerceIn(0f, 1f) * duration).toLong())
    }

    fun dismissPlayer() {
        stopPianoAudition()
        playback.stop()
    }

    fun auditionPianoNote(midiNote: Int) {
        val sampler = pianoSampler ?: return
        viewModelScope.launch {
            sampler.loadAsync()
            if (!pianoAuditionArmed) {
                if (sampler.arm(TakeType.VOICE_PIANO).isSuccess) {
                    pianoAuditionArmed = true
                }
            }
            sampler.noteOn(midiNote, 100)
            delay(650L)
            sampler.noteOff(midiNote)
        }
    }

    fun stopPianoAudition() {
        if (pianoAuditionArmed) {
            pianoSampler?.disarm()
            pianoAuditionArmed = false
        }
    }

    override fun onCleared() {
        stopPianoAudition()
        super.onCleared()
    }

    fun dismissPlaybackError() {
        playbackErrorMsg.value = null
        if (playback.state.value is PlaybackState.Error) {
            playback.stop()
        }
    }

    private fun nowPlayingFrom(unassigned: List<Take>, p: PlaybackState): NowPlaying? {
        val source = p.sourceOrNull as? PlaybackSource.CommittedTake ?: return null
        val take = unassigned.firstOrNull { it.id == source.takeId } ?: return null
        val peaks = peaksCache[take.id] ?: FloatArray(0)
        val pianoTimeline = pianoCache[take.id] ?: PianoNoteTimeline.EMPTY
        return when (p) {
            is PlaybackState.Playing -> NowPlaying(take, true, p.positionMs, p.durationMs.orTake(take), peaks, pianoTimeline)
            is PlaybackState.Paused -> NowPlaying(take, false, p.positionMs, p.durationMs.orTake(take), peaks, pianoTimeline)
            is PlaybackState.Loading -> NowPlaying(take, true, 0, take.durationMs, peaks, pianoTimeline)
            is PlaybackState.Ended -> NowPlaying(take, false, 0, p.durationMs.orTake(take), peaks, pianoTimeline)
            is PlaybackState.Error -> {
                playbackErrorMsg.value = "Playback failed for \"${take.name}\": ${p.error.message}"
                null
            }
            PlaybackState.Idle -> null
        }
    }

    private fun Long.orTake(take: Take) = if (this > 0) this else take.durationMs

    private fun loadPeaks(take: Take) {
        val hasPianoMidi = take.midi != null || take.type == TakeType.PIANO || take.type == TakeType.VOICE_PIANO
        val cachedTimeline = pianoCache[take.id]
        if (hasPianoMidi && (cachedTimeline == null || cachedTimeline.isEmpty) && loadingPianoIds.add(take.id)) {
            viewModelScope.launch {
                try {
                    val timeline = withContext(Dispatchers.IO) {
                        runCatching { pianoTimelineLoader.load(take.id) }.getOrDefault(PianoNoteTimeline.EMPTY)
                    }
                    pianoCache[take.id] = timeline
                    peaksVersion.value++
                } finally {
                    loadingPianoIds.remove(take.id)
                }
            }
        }
        val path = take.audio?.peaksPath ?: return
        val cached = peaksCache[take.id]
        if (cached != null && cached.isNotEmpty() && cached.any { it > 0.0005f }) return
        viewModelScope.launch {
            val peaks = withContext(Dispatchers.IO) { runCatching { peaksLoader.load(path) }.getOrDefault(FloatArray(0)) }
            peaksCache[take.id] = peaks
            peaksVersion.value++
        }
    }

    fun toggleFavorite(songId: String) = viewModelScope.launch { songs.toggleFavorite(songId).report() }

    fun dismissDisclosure() = viewModelScope.launch { settings.dismissFirstSaveDisclosure() }

    // ── Song options sheet actions ──
    fun openSongOptions(song: Song) { _sheet.value = LibrarySheet.SongOptions(song) }
    fun openRenameSong(song: Song) { _sheet.value = LibrarySheet.RenameSong(song) }
    fun requestDeleteSong(song: Song) { _sheet.value = LibrarySheet.ConfirmDeleteSong(song) }

    fun renameSong(songId: String, name: String) = viewModelScope.launch {
        songs.rename(songId, name.trim()).report()
        closeSheet()
    }

    fun toggleFinished(song: Song) = viewModelScope.launch {
        songs.setStatus(song.id, SongStatusTransitions.toggleFinished(song.status)).report()
        closeSheet()
    }

    fun toggleArchived(song: Song) = viewModelScope.launch {
        songs.setStatus(song.id, SongStatusTransitions.toggleArchived(song.status)).report()
        closeSheet()
    }

    fun deleteSong(songId: String) = viewModelScope.launch {
        songs.softDelete(songId).report()
        closeSheet()
    }

    // ── Unassigned take sheet actions ──
    fun openUnfiledTakeOptions(take: Take) {
        _sheet.value = LibrarySheet.UnfiledTakeOptions(take)
    }

    fun openAssignSheet(take: Take) = viewModelScope.launch {
        val candidates = songs.observeSongs(SongFilter.ALL).first()
        _sheet.value = LibrarySheet.AssignTake(take, candidates)
    }

    fun openNewSongForTake(take: Take) { _sheet.value = LibrarySheet.NewSongForTake(take) }
    fun openRenameUnfiledTake(take: Take) { _sheet.value = LibrarySheet.RenameUnfiledTake(take) }
    fun requestDeleteTake(take: Take) { _sheet.value = LibrarySheet.ConfirmDeleteTake(take) }
    fun closeSheet() {
        flushStandaloneLyricsEdits()
        _sheet.value = LibrarySheet.None
    }

    fun renameUnfiledTake(takeId: String, name: String) = viewModelScope.launch {
        val trimmed = name.trim()
        if (trimmed.isNotEmpty()) {
            takes.rename(takeId, trimmed).report()
        }
        closeSheet()
    }

    fun duplicateUnfiledTake(takeId: String) = viewModelScope.launch {
        takes.duplicate(takeId).report()
        closeSheet()
    }

    fun assignTake(takeId: String, songId: String) = viewModelScope.launch {
        stopIfPlaying(takeId)
        assignTakeToSong(takeId, songId).report(); closeSheet()
    }

    fun createSongForTake(name: String, takeId: String, onCreated: (String) -> Unit = {}) = viewModelScope.launch {
        stopIfPlaying(takeId)
        createSongFromTake(name, takeId).report().onSuccess { onCreated(it.id) }; closeSheet()
    }

    /** §9.2 two-phase deletion, step 1: release the player before the row is soft-deleted. */
    fun deleteTake(takeId: String) = viewModelScope.launch { stopIfPlaying(takeId); takes.softDelete(takeId).report(); closeSheet() }

    fun enterTakeSelectionMode(initialTakeId: String? = null) {
        filter.value = LibraryFilter.ALL
        takeSelection.value = if (initialTakeId != null) setOf(initialTakeId) else emptySet()
        _sheet.value = LibrarySheet.None
    }

    fun toggleTakeSelection(takeId: String) {
        val current = takeSelection.value ?: return
        takeSelection.value = if (takeId in current) current - takeId else current + takeId
    }

    fun selectAllUnfiledTakes() {
        val unassigned = when (val s = state.value) {
            is LibraryState.Populated -> s.unassignedTakes
            is LibraryState.Filtered -> s.unassignedTakes
            else -> emptyList()
        }
        val visibleIds = unassigned.mapTo(LinkedHashSet()) { it.id }
        val current = takeSelection.value ?: emptySet()
        takeSelection.value = if (visibleIds.isNotEmpty() && visibleIds.all { it in current }) {
            emptySet()
        } else {
            visibleIds
        }
    }

    fun exitTakeSelectionMode() {
        takeSelection.value = null
    }

    fun requestDeleteSelectedTakes() {
        val unassigned = when (val s = state.value) {
            is LibraryState.Populated -> s.unassignedTakes
            is LibraryState.Filtered -> s.unassignedTakes
            else -> emptyList()
        }
        val selected = state.value.selectedTakeIds
        if (selected.isEmpty()) return
        val toDelete = unassigned.filter { it.id in selected }
        if (toDelete.isEmpty()) return
        _sheet.value = LibrarySheet.ConfirmDeleteTakes(toDelete)
    }

    fun confirmDeleteSelectedTakes() = viewModelScope.launch {
        val ids = takeSelection.value.orEmpty()
        if (ids.isEmpty()) {
            takeSelection.value = null
            closeSheet()
            return@launch
        }
        if (playback.state.value.sourceOrNull?.takeId in ids) {
            playback.stop()
        }
        ids.forEach { id ->
            takes.softDelete(id).report()
        }
        takeSelection.value = null
        closeSheet()
    }

    private fun stopIfPlaying(takeId: String) { if (playback.state.value.sourceOrNull?.takeId == takeId) playback.stop() }

    // ── Unassigned standalone lyrics sheet & editor actions ──
    private var standaloneLyricsAutosaveJob: Job? = null

    init {
        viewModelScope.launch {
            lyrics?.flushDrafts()
        }
    }

    fun observeStandaloneLyrics(documentId: String): Flow<LyricsDocument?> =
        lyrics?.observeDocumentById(documentId) ?: flowOf(null)

    fun openUnfiledLyricsOptions(doc: LyricsDocument) {
        flushStandaloneLyricsEdits()
        _sheet.value = LibrarySheet.UnfiledLyricsOptions(doc)
    }

    fun openStandaloneLyrics(documentId: String) {
        _sheet.value = LibrarySheet.EditStandaloneLyrics(documentId)
    }

    fun openAssignLyricsSheet(doc: LyricsDocument) = viewModelScope.launch {
        lyrics?.flushDrafts()
        val candidates = songs.observeSongs(SongFilter.ALL).first()
        _sheet.value = LibrarySheet.AssignLyrics(doc, candidates)
    }

    fun openNewSongForLyrics(doc: LyricsDocument) {
        flushStandaloneLyricsEdits()
        _sheet.value = LibrarySheet.NewSongForLyrics(doc)
    }

    fun openRenameStandaloneLyrics(doc: LyricsDocument, returnToEditor: Boolean = true) {
        flushStandaloneLyricsEdits()
        _sheet.value = LibrarySheet.RenameStandaloneLyrics(doc, returnToEditor = returnToEditor)
    }

    fun requestDeleteStandaloneLyrics(doc: LyricsDocument) {
        _sheet.value = LibrarySheet.ConfirmDeleteStandaloneLyrics(doc)
    }

    fun assignLyrics(documentId: String, songId: String) = viewModelScope.launch {
        lyrics?.flushDrafts()
        assignLyricsToSong?.invoke(documentId, songId)?.report()
        closeSheet()
    }

    fun createSongForLyrics(name: String, documentId: String, onCreated: (String) -> Unit = {}) = viewModelScope.launch {
        lyrics?.flushDrafts()
        createSongFromLyrics?.invoke(name, documentId)?.report()?.onSuccess { onCreated(it.id) }
        closeSheet()
    }

    fun renameStandaloneLyrics(documentId: String, name: String, returnToEditor: Boolean = true) = viewModelScope.launch {
        lyrics?.renameDocument(documentId, name.trim())?.report()
        if (returnToEditor) {
            _sheet.value = LibrarySheet.EditStandaloneLyrics(documentId)
        } else {
            closeSheet()
        }
    }

    fun deleteStandaloneLyrics(documentId: String) = viewModelScope.launch {
        lyrics?.deleteDocument(documentId)?.report()
        closeSheet()
    }

    /**
     * Immediately persists [text] to local draft state on every keystroke so no lyrics are lost if
     * the app process is interrupted, then commits to the database after a brief debounce.
     */
    fun editStandaloneSection(sectionId: String, text: String) {
        val repo = lyrics ?: return
        repo.saveSectionDraft(sectionId, text)
        standaloneLyricsAutosaveJob?.cancel()
        standaloneLyricsAutosaveJob = viewModelScope.launch {
            delay(250L)
            repo.updateSectionText(sectionId, text).report()
        }
    }

    fun flushStandaloneLyricsEdits() {
        val repo = lyrics ?: return
        standaloneLyricsAutosaveJob?.cancel()
        standaloneLyricsAutosaveJob = null
        viewModelScope.launch {
            repo.flushDrafts().report()
        }
    }

    fun insertStandaloneSection(documentId: String, tag: SectionTag = SectionTag.VERSE, customLabel: String? = null) = viewModelScope.launch {
        lyrics?.flushDrafts()
        lyrics?.insertSectionInDocument(documentId, tag, customLabel, null)?.report()
    }

    fun retagStandaloneSection(sectionId: String, tag: SectionTag, customLabel: String? = null) = viewModelScope.launch {
        lyrics?.flushDrafts()
        lyrics?.updateSectionTag(sectionId, tag, customLabel)?.report()
    }

    fun deleteStandaloneSection(sectionId: String) = viewModelScope.launch {
        lyrics?.deleteSection(sectionId)?.report()
    }

    // ── recovery banner (§9.4 step 5) ──

    fun keepRecovered() = viewModelScope.launch {
        val prompt = recoveryManager.state.value as? AudioRecoveryManager.RecoveryState.Prompt ?: return@launch
        recoveryManager.set(AudioRecoveryManager.RecoveryState.Restoring)
        val kept = mutableListOf<String>()
        prompt.orphans.forEach { orphan ->
            if (orphan.isNoise) recoverTake.discard(orphan)
            else recoverTake.keep(orphan).onSuccess { kept += it.id }.onFailure { logger.error(TAG, it.domainError) }
        }
        recoveryManager.set(AudioRecoveryManager.RecoveryState.Restored(kept))
    }

    fun requestDiscardRecovered() {
        (recoveryManager.state.value as? AudioRecoveryManager.RecoveryState.Prompt)?.let {
            recoveryManager.set(AudioRecoveryManager.RecoveryState.DiscardConfirm(it.orphans))
        }
    }

    fun cancelDiscardRecovered() {
        (recoveryManager.state.value as? AudioRecoveryManager.RecoveryState.DiscardConfirm)?.let {
            recoveryManager.set(AudioRecoveryManager.RecoveryState.Prompt(it.orphans))
        }
    }

    fun confirmDiscardRecovered() = viewModelScope.launch {
        val confirm = recoveryManager.state.value as? AudioRecoveryManager.RecoveryState.DiscardConfirm ?: return@launch
        confirm.orphans.forEach { recoverTake.discard(it).onFailure { t -> logger.error(TAG, t.domainError) } }
        recoveryManager.clear()
    }

    fun dismissRecovered() { recoveryManager.clear() }

    // ── Import (bundles, standalone audio takes, .txt lyrics) ──
    fun openImportSheet() {
        _sheet.value = LibrarySheet.Import()
    }

    fun importFile(displayName: String, mimeType: String?, openStream: () -> InputStream?) = viewModelScope.launch {
        val imp = importer ?: return@launch
        _sheet.value = LibrarySheet.Import(isBusy = true, statusTitle = "Importing…", statusBody = displayName)
        val result = imp.importFromStream(displayName = displayName, mimeType = mimeType, targetSongId = null, openStream = openStream)
        result.fold(
            onSuccess = { imported ->
                _sheet.value = when (imported) {
                    is ImportResult.SongBundleImported -> LibrarySheet.Import(
                        isBusy = false,
                        statusTitle = "Imported \"${imported.songName}\"",
                        statusBody = buildString {
                            append("${imported.takeCount} take${if (imported.takeCount == 1) "" else "s"}")
                            if (imported.sectionCount > 0) append(" · ${imported.sectionCount} lyric section${if (imported.sectionCount == 1) "" else "s"}")
                            if (imported.noteCount > 0) append(" · ${imported.noteCount} note${if (imported.noteCount == 1) "" else "s"}")
                        },
                        importedSongId = imported.songId,
                    )
                    is ImportResult.TakeImported -> LibrarySheet.Import(
                        isBusy = false,
                        statusTitle = "Imported take \"${imported.takeName}\"",
                        statusBody = "Saved to Unfiled takes at the top of your library.",
                    )
                    is ImportResult.LyricsImported -> LibrarySheet.Import(
                        isBusy = false,
                        statusTitle = "Imported lyrics \"${imported.documentName}\"",
                        statusBody = "${imported.sectionCount} section${if (imported.sectionCount == 1) "" else "s"} saved to Unfiled lyrics.",
                    )
                }
            },
            onFailure = { err ->
                _sheet.value = LibrarySheet.Import(
                    isBusy = false,
                    statusTitle = "Import failed",
                    statusBody = err.message ?: "Could not read \"$displayName\".",
                    isError = true,
                )
            },
        )
    }

    private fun <T> Result<T>.report(): Result<T> = onFailure { t -> t.domainError.let { logger.error(TAG, it); _errors.tryEmit(it) } }

    companion object {
        private const val TAG = "LibraryViewModel"
        fun QualityMode.label() = when (this) { QualityMode.STANDARD -> "Standard"; QualityMode.LOSSLESS -> "Lossless" }
    }
}
