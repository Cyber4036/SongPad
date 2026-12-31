package com.songpad.app

import android.content.Context
import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.navigation3.rememberViewModelStoreNavEntryDecorator
import androidx.navigation3.runtime.NavKey
import androidx.navigation3.runtime.entryProvider
import androidx.navigation3.runtime.rememberNavBackStack
import androidx.navigation3.runtime.rememberSaveableStateHolderNavEntryDecorator
import androidx.navigation3.ui.NavDisplay
import com.songpad.app.importing.DestinationMode
import com.songpad.app.importing.ImportFlowUiState
import com.songpad.app.importing.IncomingImportPayload
import com.songpad.app.importing.IncomingIntentParser
import com.songpad.app.importing.UnifiedImportPreviewSheet
import com.songpad.app.navigation.DeepLinkResolver
import com.songpad.app.navigation.ExportKey
import com.songpad.app.navigation.LibraryKey
import com.songpad.app.navigation.RecordKey
import com.songpad.app.navigation.SearchKey
import com.songpad.app.navigation.SettingsKey
import com.songpad.app.navigation.SongDetailKey
import com.songpad.app.navigation.SongPadActionRail
import com.songpad.app.navigation.SongPadBottomBar
import com.songpad.app.navigation.isTopLevel
import com.songpad.core.ui.theme.rememberIsCompactLandscape
import com.songpad.core.ui.theme.rememberIsImeVisible
import com.songpad.app.settings.SettingsScreen
import com.songpad.core.model.data.NudgeRepository
import com.songpad.core.model.data.SettingsRepository
import com.songpad.core.model.data.SongRepository
import com.songpad.core.model.export.ImportDestination
import com.songpad.core.model.export.ImportFileKind
import com.songpad.core.model.export.ImportResult
import com.songpad.core.model.export.SongPadImporter
import com.songpad.core.model.export.StagedImportItem
import com.songpad.core.model.nudge.NudgeCandidate
import com.songpad.core.model.nudge.NudgeKind
import com.songpad.core.model.nudge.ReminderCodec
import com.songpad.core.model.nudge.ReminderItem
import com.songpad.core.model.nudge.ReminderPreset
import com.songpad.core.model.nudge.ReminderScheduler
import com.songpad.core.model.nudge.ReminderSummary
import com.songpad.core.model.song.Song
import com.songpad.core.model.song.SongFilter
import com.songpad.core.model.time.Clock
import com.songpad.core.ui.components.ReminderSheetItem
import com.songpad.core.ui.components.RemindersSheet
import com.songpad.core.ui.components.SongPadBottomSheet
import com.songpad.core.ui.theme.SongPadTheme
import com.songpad.core.ui.theme.ThemePreference
import com.songpad.core.ui.theme.ThemeVariant
import com.songpad.feature.capture.ui.RecordScreen
import com.songpad.feature.export.ui.ExportScreen
import com.songpad.feature.search.SearchScreen
import com.songpad.feature.song.detail.SongDetailScreen
import com.songpad.feature.song.detail.SongDetailTab
import com.songpad.feature.song.library.LibraryScreen
import dagger.hilt.android.AndroidEntryPoint
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import java.io.ByteArrayInputStream
import java.io.InputStream
import javax.inject.Inject

data class ImportInputSource(
    val displayName: String,
    val mimeType: String?,
    val openStream: () -> InputStream?,
)

@HiltViewModel
class MainViewModel @Inject constructor(
    settings: SettingsRepository,
    private val deepLinks: DeepLinkResolver,
    private val nudges: NudgeRepository,
    private val reminderScheduler: ReminderScheduler,
    private val clock: Clock,
    private val songs: SongRepository,
    private val importer: SongPadImporter,
) : ViewModel() {

    val themeVariant: StateFlow<String?> = settings.themeVariant.stateIn(
        viewModelScope,
        SharingStarted.Eagerly,
        runBlocking { settings.themeVariant.first() },
    )

    val availableSongs: StateFlow<List<Song>> = songs.observeSongs(SongFilter.ALL)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    private val _importState = MutableStateFlow(ImportFlowUiState())
    val importState: StateFlow<ImportFlowUiState> = _importState.asStateFlow()

    val reminderSummary: StateFlow<ReminderSummary> = nudges.observeHistory()
        .map { list -> ReminderCodec.summarize(list, System.currentTimeMillis()) }
        .stateIn(
            viewModelScope,
            SharingStarted.WhileSubscribed(5_000),
            ReminderSummary(emptyList(), 0, emptyMap(), emptyMap()),
        )

    val unreadNudgeCount: StateFlow<Int> = reminderSummary
        .map { it.unreadDueCount }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), 0)

    /** External entry (notification / VIEW intent): the back stack is rebuilt as Library → target. */
    val deepLinkTargets = MutableSharedFlow<NavKey>(extraBufferCapacity = 1)
    /** In-app navigation: the target is pushed, so back returns to where the user tapped. */
    val inAppTargets = MutableSharedFlow<NavKey>(extraBufferCapacity = 1)

    fun onIntent(intent: Intent?, context: Context? = null) {
        val importPayload = IncomingIntentParser.parse(intent)
        if (importPayload != null && !importPayload.isEmpty && context != null) {
            stageIncomingPayload(context, importPayload)
            return
        }
        viewModelScope.launch { deepLinks.resolve(intent?.data)?.let { deepLinkTargets.tryEmit(it) } }
    }

    fun stageIncomingPayload(context: Context, payload: IncomingImportPayload, preselectedSongId: String? = null) {
        val sources = buildList {
            payload.uris.forEach { uri ->
                val name = IncomingIntentParser.resolveDisplayName(context, uri)
                val mime = runCatching { context.contentResolver.getType(uri) }.getOrNull() ?: payload.mimeType
                add(ImportInputSource(name, mime) { runCatching { context.contentResolver.openInputStream(uri) }.getOrNull() })
            }
            if (payload.uris.isEmpty() && !payload.sharedText.isNullOrBlank()) {
                val base = payload.sharedSubject?.ifBlank { null } ?: "Shared Lyrics"
                val fileName = if (base.endsWith(".txt", ignoreCase = true)) base else "$base.txt"
                val bytes = payload.sharedText.toByteArray(Charsets.UTF_8)
                add(ImportInputSource(fileName, "text/plain") { ByteArrayInputStream(bytes) })
            }
        }
        stageSources(sources, preselectedSongId)
    }

    fun stageSources(sources: List<ImportInputSource>, preselectedSongId: String? = null) {
        if (sources.isEmpty()) return
        // Clean up any prior staged files before starting a new import flow
        _importState.value.stagedItems.forEach { importer.discardStagedImport(it) }
        _importState.value = ImportFlowUiState(isStaging = true)

        viewModelScope.launch {
            val staged = mutableListOf<StagedImportItem>()
            val errors = mutableListOf<String>()
            for (src in sources) {
                importer.stageImportStream(src.displayName, src.mimeType, src.openStream)
                    .onSuccess { staged += it }
                    .onFailure { err -> errors += "${src.displayName}: ${err.message ?: "Unsupported file"}" }
            }
            val firstSuggested = staged.firstOrNull { it.kind != ImportFileKind.SONG_BUNDLE }?.suggestedTitle.orEmpty()
            val initialDestMode = when {
                preselectedSongId != null -> DestinationMode.EXISTING_SONG
                else -> DestinationMode.UNFILED
            }
            val defaultSongId = preselectedSongId ?: availableSongs.value.firstOrNull()?.id
            _importState.value = ImportFlowUiState(
                isStaging = false,
                stagedItems = staged,
                stageErrors = errors,
                destinationMode = initialDestMode,
                newSongName = firstSuggested,
                selectedSongId = defaultSongId,
                completionTitle = if (staged.isEmpty() && errors.isNotEmpty()) "Could not import files" else null,
                completionBody = if (staged.isEmpty() && errors.isNotEmpty()) errors.joinToString("\n") else null,
                isError = staged.isEmpty() && errors.isNotEmpty(),
            )
        }
    }

    fun removeStagedItem(itemId: String) {
        _importState.update { state ->
            val target = state.stagedItems.firstOrNull { it.id == itemId }
            if (target != null) importer.discardStagedImport(target)
            state.copy(stagedItems = state.stagedItems.filterNot { it.id == itemId })
        }
    }

    fun setImportDestinationMode(mode: DestinationMode) {
        _importState.update { state ->
            val fallbackSongId = if (mode == DestinationMode.EXISTING_SONG && state.selectedSongId == null) {
                availableSongs.value.firstOrNull()?.id
            } else {
                state.selectedSongId
            }
            state.copy(destinationMode = mode, selectedSongId = fallbackSongId)
        }
    }

    fun setImportNewSongName(name: String) {
        _importState.update { it.copy(newSongName = name) }
    }

    fun setImportSelectedSongId(songId: String) {
        _importState.update { it.copy(selectedSongId = songId, destinationMode = DestinationMode.EXISTING_SONG) }
    }

    fun commitStagedImports() {
        val current = _importState.value
        if (current.isImporting || current.stagedItems.isEmpty()) return
        _importState.update { it.copy(isImporting = true) }

        viewModelScope.launch {
            val results = mutableListOf<ImportResult>()
            val failures = mutableListOf<String>()
            var batchCreatedSongId: String? = null
            val requestedDest = current.toDestination()

            for (item in current.stagedItems) {
                val effectiveDest = if (item.kind != ImportFileKind.SONG_BUNDLE && requestedDest is ImportDestination.NewSong) {
                    val existingBatchId = batchCreatedSongId
                    if (existingBatchId != null) {
                        ImportDestination.ExistingSong(existingBatchId)
                    } else {
                        requestedDest
                    }
                } else {
                    requestedDest
                }
                importer.commitStagedImport(item, effectiveDest)
                    .onSuccess { res ->
                        results += res
                        if (batchCreatedSongId == null && requestedDest is ImportDestination.NewSong) {
                            batchCreatedSongId = when (res) {
                                is ImportResult.TakeImported -> res.songId
                                is ImportResult.LyricsImported -> res.songId
                                is ImportResult.SongBundleImported -> res.songId
                            }
                        }
                    }
                    .onFailure { err ->
                        failures += "${item.displayName}: ${err.message ?: "Import failed"}"
                    }
            }

            val completedSongId = results.firstNotNullOfOrNull { res ->
                when (res) {
                    is ImportResult.SongBundleImported -> res.songId
                    is ImportResult.TakeImported -> res.songId
                    is ImportResult.LyricsImported -> res.songId
                }
            }
            val (title, body, isErr) = summarizeBatchResults(results, failures)
            _importState.value = ImportFlowUiState(
                completionTitle = title,
                completionBody = body,
                completedSongId = completedSongId,
                isError = isErr,
            )
        }
    }

    fun dismissImportSheet() {
        _importState.value.stagedItems.forEach { importer.discardStagedImport(it) }
        _importState.value = ImportFlowUiState()
    }

    private fun summarizeBatchResults(results: List<ImportResult>, failures: List<String>): Triple<String, String, Boolean> {
        if (results.isEmpty()) {
            return Triple("Import failed", failures.joinToString("\n").ifBlank { "No files were imported." }, true)
        }
        if (results.size == 1 && failures.isEmpty()) {
            return when (val r = results.single()) {
                is ImportResult.SongBundleImported -> Triple(
                    "Imported \"${r.songName}\"",
                    buildList {
                        if (r.takeCount > 0) add("${r.takeCount} take${if (r.takeCount == 1) "" else "s"}")
                        if (r.sectionCount > 0) add("${r.sectionCount} lyric section${if (r.sectionCount == 1) "" else "s"}")
                        if (r.noteCount > 0) add("${r.noteCount} note${if (r.noteCount == 1) "" else "s"}")
                    }.joinToString(" · ").ifBlank { "Song restored to your library." },
                    false,
                )
                is ImportResult.TakeImported -> Triple(
                    if (r.isMidi) "Imported MIDI take \"${r.takeName}\"" else "Imported take \"${r.takeName}\"",
                    if (r.songId != null) "Added to song." else "Saved as an unfiled take in your Library.",
                    false,
                )
                is ImportResult.LyricsImported -> Triple(
                    "Imported lyrics \"${r.documentName}\"",
                    "${r.sectionCount} section${if (r.sectionCount == 1) "" else "s"} ready to edit.",
                    false,
                )
            }
        }
        val takesCount = results.count { it is ImportResult.TakeImported }
        val songsCount = results.count { it is ImportResult.SongBundleImported }
        val lyricsCount = results.count { it is ImportResult.LyricsImported }
        val parts = buildList {
            if (songsCount > 0) add("$songsCount song project${if (songsCount == 1) "" else "s"}")
            if (takesCount > 0) add("$takesCount take${if (takesCount == 1) "" else "s"}")
            if (lyricsCount > 0) add("$lyricsCount lyrics file${if (lyricsCount == 1) "" else "s"}")
        }
        val body = buildString {
            append("Imported ${parts.joinToString(", ")}.")
            if (failures.isNotEmpty()) {
                append("\nSkipped ${failures.size}: ${failures.first()}")
            }
        }
        return Triple("Imported ${results.size} files", body, false)
    }

    /** In-app reminder tap on a take — same resolution as the `songpad://take/{id}` notification deep link,
     * so both paths land on the same Song's Takes tab, scrolled to that take. */
    fun openTake(takeId: String) = viewModelScope.launch { inAppTargets.tryEmit(deepLinks.resolve(host = "take", id = takeId)) }

    fun openReminder(songId: String, takeId: String?) {
        if (takeId != null) {
            openTake(takeId)
        } else if (songId.isNotBlank()) {
            inAppTargets.tryEmit(SongDetailKey(songId))
        }
    }

    fun markReminderRead(id: String) = viewModelScope.launch {
        reminderScheduler.cancel(id)
        nudges.markRead(id)
    }

    fun markAllRemindersRead() = viewModelScope.launch {
        reminderSummary.value.dueReminders
            .filterNot { it.isRead }
            .forEach {
                reminderScheduler.cancel(it.id)
                nudges.markRead(it.id)
            }
    }

    fun createCustomReminder(title: String, preset: ReminderPreset) = viewModelScope.launch {
        val cleanTitle = title.trim()
        if (cleanTitle.isEmpty()) return@launch
        val now = clock.nowMillis()
        val dueAtMillis = now + preset.offsetMillis
        val message = when (preset) {
            ReminderPreset.LATER_TODAY -> "Reminder set for later today."
            ReminderPreset.TOMORROW -> "Reminder set for tomorrow."
            ReminderPreset.IN_3_DAYS -> "Reminder set for 3 days from now."
        }
        val candidate = NudgeCandidate(
            kind = NudgeKind.USER_REMINDER,
            targetSongId = null,
            targetTakeId = null,
            songName = cleanTitle,
        )
        nudges.record(candidate, cleanTitle, ReminderCodec.encodeBody(dueAtMillis, preset, message))
            .onSuccess { recorded ->
                reminderScheduler.schedule(ReminderCodec.toReminderItem(recorded, now))
            }
    }
}

@AndroidEntryPoint
class MainActivity : ComponentActivity() {
    private val viewModel: MainViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        if (savedInstanceState == null) viewModel.onIntent(intent, applicationContext)
        setContent {
            val themeName by viewModel.themeVariant.collectAsStateWithLifecycle()
            val dark = isSystemInDarkTheme()
            val variant = ThemePreference.fromStorageValue(themeName).resolve(dark)
            SongPadTheme(variant = variant, darkTheme = variant.isDark) { SongPadApp(viewModel) }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        viewModel.onIntent(intent, applicationContext)
    }
}

@Composable
fun SongPadApp(viewModel: MainViewModel) {
    val backStack = rememberNavBackStack(LibraryKey)
    val context = LocalContext.current
    val reminderSummary by viewModel.reminderSummary.collectAsStateWithLifecycle()
    val availableSongs by viewModel.availableSongs.collectAsStateWithLifecycle()
    val importState by viewModel.importState.collectAsStateWithLifecycle()
    var showRemindersSheet by rememberSaveable { mutableStateOf(false) }
    var showQuickExportSheet by rememberSaveable { mutableStateOf(false) }
    var importRequestCount by rememberSaveable { mutableIntStateOf(0) }
    var showBottomBar by rememberSaveable { mutableStateOf(true) }

    var pendingImportSongId by rememberSaveable { mutableStateOf<String?>(null) }

    val multiFileImportPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
        val targetSongId = pendingImportSongId
        pendingImportSongId = null
        if (uris.isNotEmpty()) {
            viewModel.stageIncomingPayload(context, IncomingImportPayload(uris = uris), preselectedSongId = targetSongId)
        }
    }

    fun push(key: NavKey) { backStack.add(key) }
    fun pop() { if (backStack.size > 1) backStack.removeAt(backStack.lastIndex) }
    fun switchTopLevel(key: NavKey) {
        backStack.clear(); backStack.add(LibraryKey); if (key != LibraryKey) backStack.add(key)
    }

    LaunchedEffect(Unit) {
        viewModel.deepLinkTargets.collect { target ->
            when {
                backStack.any { it is RecordKey } -> if (target != LibraryKey) push(target)
                else -> { switchTopLevel(LibraryKey); if (target != LibraryKey) push(target) }
            }
        }
    }
    LaunchedEffect(Unit) { viewModel.inAppTargets.collect { target -> if (target == LibraryKey) switchTopLevel(LibraryKey) else push(target) } }

    val current = backStack.lastOrNull() ?: LibraryKey
    val isCompactLandscape = rememberIsCompactLandscape()
    val isImeVisible = rememberIsImeVisible()
    val showDock = current.isTopLevel && showBottomBar && !isImeVisible

    Scaffold(
        containerColor = SongPadTheme.colors.bg,
    ) { padding ->
        Row(
            Modifier
                .fillMaxSize()
                .padding(padding)
                .consumeWindowInsets(padding)
                .imePadding(),
        ) {
            Box(Modifier.weight(1f).fillMaxSize()) {
                NavDisplay(
                backStack = backStack,
                onBack = { pop() },
                entryDecorators = listOf(rememberSaveableStateHolderNavEntryDecorator(), rememberViewModelStoreNavEntryDecorator()),
                entryProvider = entryProvider {
                    entry<LibraryKey> {
                        LibraryScreen(
                            onOpenSong = { push(SongDetailKey(it)) },
                            onOpenSearch = { push(SearchKey()) },
                            onOpenSettings = { push(SettingsKey) },
                            onOpenReminders = { showRemindersSheet = true },
                            hasUnreadReminders = reminderSummary.hasUnread,
                            importRequestCount = importRequestCount,
                            onRecord = { push(RecordKey(songId = null, initialType = "VOICE", autoStart = true, openLyrics = false)) },
                            onLaunchPiano = { push(RecordKey(songId = null, initialType = "PIANO", autoStart = false, openLyrics = false)) },
                            onLaunchLyrics = { push(RecordKey(songId = null, initialType = "VOICE", autoStart = false, openLyrics = true)) },
                            onOpenLyrics = { songId, sectionId -> push(SongDetailKey(songId, SongDetailTab.LYRICS.name, sectionId)) },
                            onOpenNotes = { songId, noteId -> push(SongDetailKey(songId, SongDetailTab.NOTES.name, noteId)) },
                            onOpenTakes = { songId, takeId -> push(SongDetailKey(songId, SongDetailTab.TAKES.name, takeId)) },
                            onBottomBarVisibilityChange = { visible -> showBottomBar = visible },
                        )
                    }
                    entry<RecordKey> { key ->
                        val initialTakeType = com.songpad.core.model.take.TakeType.entries.firstOrNull { it.name == key.initialType }
                            ?: com.songpad.core.model.take.TakeType.VOICE
                        RecordScreen(
                            songId = key.songId,
                            initialType = initialTakeType,
                            autoStart = key.autoStart,
                            openLyrics = key.openLyrics,
                            onNavigateToSong = { songId -> pop(); if (key.songId == null) push(SongDetailKey(songId)) },
                            onClose = { pop() },
                        )
                    }
                    entry<SongDetailKey> { key ->
                        SongDetailScreen(
                            songId = key.songId,
                            initialTab = SongDetailTab.entries.firstOrNull { it.name == key.tab } ?: SongDetailTab.HOME,
                            targetId = key.targetId,
                            onBack = { pop() },
                            onRecord = { push(RecordKey(songId = it, initialType = "VOICE", autoStart = true, openLyrics = false)) },
                            onLaunchPiano = { push(RecordKey(songId = it, initialType = "PIANO", autoStart = false, openLyrics = false)) },
                            onLaunchLyrics = { push(RecordKey(songId = it, initialType = "VOICE", autoStart = false, openLyrics = true)) },
                            onExport = { push(ExportKey(it)) },
                            onExportTake = { songId, takeId -> push(ExportKey(songId, takeId)) },
                            onRequestImport = { targetSongId ->
                                pendingImportSongId = targetSongId
                                multiFileImportPicker.launch(arrayOf("*/*"))
                            },
                            onSearchInSong = { push(SearchKey(it)) },
                        )
                    }
                    entry<SearchKey> { key ->
                        SearchScreen(
                            songId = key.songId,
                            onBack = { pop() },
                            onOpenSong = { push(SongDetailKey(it)) },
                            onOpenLyrics = { songId, sectionId -> push(SongDetailKey(songId, SongDetailTab.LYRICS.name, sectionId)) },
                            onOpenNotes = { songId, noteId -> push(SongDetailKey(songId, SongDetailTab.NOTES.name, noteId)) },
                            onOpenTakes = { songId, takeId -> push(SongDetailKey(songId, SongDetailTab.TAKES.name, takeId)) },
                        )
                    }
                    entry<ExportKey> { key -> ExportScreen(songId = key.songId, takeId = key.takeId, onBack = { pop() }) }
                    entry<SettingsKey> {
                        SettingsScreen(
                            onBack = { pop() },
                            onOpenNudges = { showRemindersSheet = true },
                            onOpenSong = { songId -> pop(); push(SongDetailKey(songId)) },
                            onOpenUnifiedImport = {
                                pendingImportSongId = null
                                multiFileImportPicker.launch(arrayOf("*/*"))
                            },
                        )
                    }
                },
            )
            androidx.compose.animation.AnimatedVisibility(
                visible = showDock && !isCompactLandscape,
                enter = slideInVertically(tween(260, easing = FastOutSlowInEasing), initialOffsetY = { it }) + fadeIn(tween(220, easing = FastOutSlowInEasing)),
                exit = slideOutVertically(tween(220, easing = FastOutSlowInEasing), targetOffsetY = { it }) + fadeOut(tween(180, easing = FastOutSlowInEasing)),
                modifier = Modifier.align(Alignment.BottomCenter),
            ) {
                SongPadBottomBar(
                    onLyrics = { push(RecordKey(songId = null, initialType = "VOICE", autoStart = false, openLyrics = true)) },
                    onPiano = { push(RecordKey(songId = null, initialType = "PIANO", autoStart = false, openLyrics = false)) },
                    onRecord = { push(RecordKey(songId = null, initialType = "VOICE", autoStart = true, openLyrics = false)) },
                    onImportFile = {
                        pendingImportSongId = null
                        multiFileImportPicker.launch(arrayOf("*/*"))
                    },
                    onExportBackup = {
                        when (availableSongs.size) {
                            0 -> push(SettingsKey)
                            1 -> push(ExportKey(availableSongs.first().id))
                            else -> showQuickExportSheet = true
                        }
                    },
                    onShareTakes = {
                        when (availableSongs.size) {
                            0 -> push(SettingsKey)
                            1 -> push(ExportKey(availableSongs.first().id))
                            else -> showQuickExportSheet = true
                        }
                    },
                )
            }
            }
            if (isCompactLandscape && showDock) {
                SongPadActionRail(
                    onLyrics = { push(RecordKey(songId = null, initialType = "VOICE", autoStart = false, openLyrics = true)) },
                    onPiano = { push(RecordKey(songId = null, initialType = "PIANO", autoStart = false, openLyrics = false)) },
                    onRecord = { push(RecordKey(songId = null, initialType = "VOICE", autoStart = true, openLyrics = false)) },
                    onImportFile = {
                        pendingImportSongId = null
                        multiFileImportPicker.launch(arrayOf("*/*"))
                    },
                    onExportBackup = {
                        when (availableSongs.size) {
                            0 -> push(SettingsKey)
                            1 -> push(ExportKey(availableSongs.first().id))
                            else -> showQuickExportSheet = true
                        }
                    },
                    onShareTakes = {
                        when (availableSongs.size) {
                            0 -> push(SettingsKey)
                            1 -> push(ExportKey(availableSongs.first().id))
                            else -> showQuickExportSheet = true
                        }
                    },
                )
            }
        }
    }

    if (importState.isOpen) {
        UnifiedImportPreviewSheet(
            state = importState,
            songs = availableSongs,
            onRemoveItem = viewModel::removeStagedItem,
            onSelectDestinationMode = viewModel::setImportDestinationMode,
            onChangeNewSongName = viewModel::setImportNewSongName,
            onSelectSongId = viewModel::setImportSelectedSongId,
            onConfirmImport = viewModel::commitStagedImports,
            onOpenCompletedSong = { songId ->
                viewModel.dismissImportSheet()
                push(SongDetailKey(songId))
            },
            onDismiss = viewModel::dismissImportSheet,
        )
    }

    if (showQuickExportSheet) {
        val c = SongPadTheme.colors
        SongPadBottomSheet(
            onDismiss = { showQuickExportSheet = false },
            title = "Choose a song to export",
            subtitle = "Export a .songpad project, audio takes, MIDI, or lyrics.",
        ) {
            Column(modifier = Modifier.fillMaxWidth()) {
                availableSongs.forEachIndexed { idx, song ->
                    if (idx > 0) HorizontalDivider(color = c.divider.copy(alpha = 0.5f))
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable {
                                showQuickExportSheet = false
                                push(ExportKey(song.id))
                            }
                            .padding(vertical = 14.dp, horizontal = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween,
                    ) {
                        Text(
                            text = song.name,
                            style = MaterialTheme.typography.bodyLarge.copy(fontWeight = FontWeight.Medium),
                            color = c.text,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f),
                        )
                        Text(
                            text = "Export",
                            style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.SemiBold),
                            color = c.accent,
                        )
                    }
                }
            }
        }
    }

    if (showRemindersSheet) {
        RemindersSheet(
            dueReminders = reminderSummary.dueReminders.map { it.toSheetItem() },
            scheduledReminders = reminderSummary.scheduledReminders.map { it.toSheetItem() },
            onDismiss = { showRemindersSheet = false },
            onOpenReminder = { songId, takeId ->
                showRemindersSheet = false
                if (songId.isNotBlank() || takeId != null) {
                    viewModel.openReminder(songId, takeId)
                }
            },
            onClearReminder = { id -> viewModel.markReminderRead(id) },
            onMarkAllRead = if (reminderSummary.hasUnread) {
                { viewModel.markAllRemindersRead() }
            } else {
                null
            },
            presets = ReminderPreset.entries.map { it.name to it.label },
            onCreateCustomReminder = { title, presetName ->
                ReminderPreset.entries.firstOrNull { it.name == presetName }?.let { preset ->
                    viewModel.createCustomReminder(title, preset)
                }
            },
        )
    }
}

private fun ReminderItem.toSheetItem(): ReminderSheetItem = ReminderSheetItem(
    id = id,
    songId = targetSongId.orEmpty(),
    songTitle = title,
    dueLabel = body,
    isDue = isDue,
    isRead = isRead,
    presetLabel = preset?.label,
    takeId = targetTakeId,
    takeTitle = null,
)
