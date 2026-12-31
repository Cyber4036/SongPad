package com.songpad.feature.song.library

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.SwapVert
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.Archive
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Checklist
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.Pause
import androidx.compose.material.icons.outlined.PlayArrow
import androidx.compose.material.icons.outlined.PlaylistAdd
import androidx.compose.material.icons.outlined.Replay
import androidx.compose.material.icons.outlined.SortByAlpha
import androidx.compose.material.icons.outlined.Star
import androidx.compose.material.icons.outlined.StarOutline
import androidx.compose.material.icons.outlined.Unarchive
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.songpad.core.audio.recovery.AudioRecoveryManager
import com.songpad.core.model.data.SearchResults
import com.songpad.core.model.lyrics.LyricsDocument
import com.songpad.core.model.lyrics.SectionTag
import com.songpad.core.model.song.Song
import com.songpad.core.model.song.SongFilter
import com.songpad.core.model.song.SongStatus
import com.songpad.core.model.song.SongStatusTransitions
import com.songpad.core.model.state.QualityDisclosureState
import com.songpad.core.model.take.Take
import com.songpad.core.model.take.TakeStatus
import com.songpad.core.model.take.TakeType
import com.songpad.core.model.usecase.DurationFormat
import com.songpad.core.ui.components.ConfirmDialog
import com.songpad.core.ui.components.EmptyLibraryState
import com.songpad.core.ui.components.EmptyState
import com.songpad.core.ui.components.ExpandableSearchBar
import com.songpad.core.ui.components.FilterPill
import com.songpad.core.ui.components.HeaderActionCluster
import com.songpad.core.ui.components.IconAction
import com.songpad.core.ui.components.ImportBottomSheet
import com.songpad.core.ui.components.InlineDisclosure
import com.songpad.core.ui.components.PillSearchBar
import com.songpad.core.ui.components.PrimaryButton
import com.songpad.core.ui.components.RecordButton
import com.songpad.core.ui.components.RibbonPlayer
import com.songpad.core.ui.components.SecondaryButton
import com.songpad.core.ui.components.SectionHeader
import com.songpad.core.ui.components.SheetOptionGroup
import com.songpad.core.ui.components.SheetOptionRow
import com.songpad.core.ui.components.SongListItem
import com.songpad.core.ui.components.SongPadBottomSheet
import com.songpad.core.ui.components.SongPadBrandTile
import com.songpad.core.ui.components.TagChip
import com.songpad.core.ui.components.TagTone
import com.songpad.core.ui.components.TextInputDialog
import com.songpad.core.ui.components.UnfiledLyricsRow
import com.songpad.core.ui.components.UnfiledTakeRow
import com.songpad.core.ui.components.UnfiledTakesContainer
import com.songpad.core.ui.icons.SongPadIcons
import com.songpad.core.ui.theme.Radii
import com.songpad.core.ui.theme.SongPadFonts
import com.songpad.core.ui.theme.SongPadTheme
import com.songpad.core.ui.theme.Spacing
import com.songpad.core.ui.theme.rememberIsCompactLandscape
import com.songpad.core.ui.theme.rememberIsImeVisible
import com.songpad.feature.song.detail.BatchTakeSelectionBottomBar
import com.songpad.feature.song.detail.NowPlaying
import com.songpad.feature.song.detail.PianoPlaybackDock
import java.text.DateFormat
import java.util.Date

/** Phase 0 §14 library redesigned to match Capture.html: Editorial header, inline PillSearchBar with FTS5 snippets, filter pills, Unfiled card, and Song cards with take/section counts and `•••` sheet. */
@Composable
fun LibraryScreen(
    onOpenSong: (String) -> Unit,
    onOpenSearch: () -> Unit,
    onOpenSettings: () -> Unit,
    onOpenReminders: () -> Unit = {},
    hasUnreadReminders: Boolean = false,
    importRequestCount: Int = 0,
    onRecord: () -> Unit,
    onLaunchPiano: () -> Unit = {},
    onLaunchLyrics: () -> Unit = {},
    onOpenLyrics: (songId: String, sectionId: String) -> Unit = { songId, _ -> onOpenSong(songId) },
    onOpenNotes: (songId: String, noteId: String) -> Unit = { songId, _ -> onOpenSong(songId) },
    onOpenTakes: (songId: String, takeId: String) -> Unit = { songId, _ -> onOpenSong(songId) },
    onBottomBarVisibilityChange: (Boolean) -> Unit = {},
    viewModel: LibraryViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val sheet by viewModel.sheet.collectAsStateWithLifecycle()
    val recovery by viewModel.recoveryState.collectAsStateWithLifecycle()
    val query by viewModel.searchQuery.collectAsStateWithLifecycle()
    val searchResults by viewModel.searchResults.collectAsStateWithLifecycle()
    val context = LocalContext.current

    var searchExpanded by rememberSaveable { mutableStateOf(false) }
    val isSearchActive = searchExpanded || query.isNotEmpty()
    val isCompactLandscape = rememberIsCompactLandscape()
    val isImeVisible = rememberIsImeVisible()
    // In landscape, the vertical action pill sits on the right side and never competes with the
    // bottom player, so keep it steady during playback instead of shifting the layout around.
    val shouldShowBottomDock = !state.isTakeSelectionMode && !isSearchActive && !isImeVisible &&
        (isCompactLandscape || state.nowPlaying == null)
    // Preserve the last NowPlaying so the playback bar smoothly animates out when dismissed.
    var lastNowPlaying by remember { mutableStateOf<NowPlaying?>(null) }
    if (state.nowPlaying != null) {
        lastNowPlaying = state.nowPlaying
    }
    LaunchedEffect(state.nowPlaying) {
        if (state.nowPlaying != null) {
            viewModel.ensureTakePlaybackAssetsLoaded(state.nowPlaying!!.take)
        }
    }
    DisposableEffect(state.nowPlaying?.take?.id) {
        onDispose { viewModel.stopPianoAudition() }
    }

    LaunchedEffect(shouldShowBottomDock) {
        onBottomBarVisibilityChange(shouldShowBottomDock)
    }
    DisposableEffect(Unit) {
        onDispose { onBottomBarVisibilityChange(true) }
    }

    BackHandler(enabled = state.isTakeSelectionMode) { viewModel.exitTakeSelectionMode() }
    BackHandler(enabled = isSearchActive) {
        searchExpanded = false
        viewModel.setSearchQuery("")
    }

    LaunchedEffect(importRequestCount) {
        if (importRequestCount > 0) viewModel.openImportSheet()
    }

    val importPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
        if (uri != null) {
            val name = context.resolveDisplayName(uri) ?: "imported_file"
            val mime = context.contentResolver.getType(uri)
            viewModel.importFile(name, mime) { context.contentResolver.openInputStream(uri) }
        }
    }

    Box(Modifier.fillMaxSize()) {
        Column(Modifier.fillMaxSize()) {
            if (isCompactLandscape) {
                if (isSearchActive) {
                    // Single-row 48dp Search Header in landscape so results stay visible above keyboard
                    val searchFocus = remember { FocusRequester() }
                    LaunchedEffect(isSearchActive) {
                        runCatching { searchFocus.requestFocus() }
                    }
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = Spacing.screen, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        IconAction(
                            icon = Icons.AutoMirrored.Filled.KeyboardArrowLeft,
                            contentDescription = "Close search",
                            onClick = {
                                searchExpanded = false
                                viewModel.setSearchQuery("")
                            },
                            outlined = true,
                        )
                        PillSearchBar(
                            query = query,
                            onQueryChange = viewModel::setSearchQuery,
                            placeholder = "Search songs, lyrics, notes",
                            focusRequester = searchFocus,
                            onDismiss = {
                                searchExpanded = false
                                viewModel.setSearchQuery("")
                            },
                            modifier = Modifier.weight(1f),
                        )
                    }
                } else {
                    // Merged Single-Row Header + Inline Filter Pills in landscape (saves ~56dp!)
                    CompactLandscapeLibraryHeader(
                        hasUnreadReminders = hasUnreadReminders,
                        selectedFilter = state.filter,
                        sortOrder = state.sortOrder,
                        onOpenSort = viewModel::openSortSheet,
                        onSelectFilter = viewModel::setFilter,
                        onSearchClick = { searchExpanded = true },
                        onOpenReminders = onOpenReminders,
                        onOpenSettings = onOpenSettings,
                    )
                }
            } else {
                // Clean header without "Caught so far" kicker line
                LibraryHeader(
                    hasUnreadReminders = hasUnreadReminders,
                    searchActive = isSearchActive,
                    onSearchClick = {
                        if (isSearchActive) {
                            searchExpanded = false
                            viewModel.setSearchQuery("")
                        } else {
                            searchExpanded = true
                        }
                    },
                    onOpenReminders = onOpenReminders,
                    onOpenSettings = onOpenSettings,
                )

                ExpandableSearchBar(
                    expanded = isSearchActive,
                    query = query,
                    onQueryChange = viewModel::setSearchQuery,
                    onCollapse = {
                        searchExpanded = false
                        viewModel.setSearchQuery("")
                    },
                    placeholder = "Search songs, lyrics, notes",
                )
            }

            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth(),
            ) {
                Column(Modifier.fillMaxSize()) {
                    if (query.trim().isNotEmpty()) {
                        InlineSearchResultsList(
                            query = query.trim(),
                            results = searchResults,
                            onOpenSong = onOpenSong,
                            onOpenLyrics = onOpenLyrics,
                            onOpenStandaloneLyrics = { docId -> viewModel.openStandaloneLyrics(docId) },
                            onOpenNotes = onOpenNotes,
                            onOpenTakes = onOpenTakes,
                            modifier = Modifier.weight(1f),
                        )
                    } else {
                        RecoveryBanner(recovery, viewModel)
                        if (!isCompactLandscape) {
                            LibraryFilterSortRow(
                                selectedFilter = state.filter,
                                sortOrder = state.sortOrder,
                                onOpenSort = viewModel::openSortSheet,
                                onSelectFilter = viewModel::setFilter,
                            )
                        }
                        (state.disclosure as? QualityDisclosureState.FirstSaveDisclosure)?.let {
                            InlineDisclosure(
                                text = "Recording in Standard quality. Lossless uses about 3× the space and applies to new recordings only.",
                                actionLabel = "Change →",
                                onAction = onOpenSettings,
                                onDismiss = viewModel::dismissDisclosure,
                                modifier = Modifier.padding(horizontal = Spacing.screen, vertical = Spacing.xs),
                            )
                        }
                        state.playbackError?.let { errorMsg ->
                            PlaybackErrorBanner(
                                message = errorMsg,
                                onDismiss = viewModel::dismissPlaybackError,
                                modifier = Modifier.padding(horizontal = Spacing.screen, vertical = Spacing.xs),
                            )
                        }
                        when (val s = state) {
                            is LibraryState.Loading -> Unit
                            is LibraryState.EmptyLibrary -> EmptyLibraryState(
                                onStartRecording = onRecord,
                                modifier = Modifier.weight(1f),
                            )
                            is LibraryState.Populated -> SongList(
                                songs = s.songs,
                                unassigned = s.unassignedTakes,
                                unassignedLyrics = s.unassignedLyrics,
                                nowPlaying = s.nowPlaying,
                                filter = s.filter,
                                activeReminderSongIds = s.activeReminderSongIds,
                                isTakeSelectionMode = s.isTakeSelectionMode,
                                selectedTakeIds = s.selectedTakeIds,
                                onOpenSong = onOpenSong,
                                vm = viewModel,
                                modifier = Modifier.weight(1f),
                            )
                            is LibraryState.Filtered -> SongList(
                                songs = s.songs,
                                unassigned = s.unassignedTakes,
                                unassignedLyrics = s.unassignedLyrics,
                                nowPlaying = s.nowPlaying,
                                filter = s.filter,
                                activeReminderSongIds = s.activeReminderSongIds,
                                isTakeSelectionMode = s.isTakeSelectionMode,
                                selectedTakeIds = s.selectedTakeIds,
                                onOpenSong = onOpenSong,
                                vm = viewModel,
                                modifier = Modifier.weight(1f),
                            )
                        }
                    }
                }

                // Floating playback bar + quick-record FAB overlaid with a soft bottom-to-top gradient fade
                // so scrolled content glides visibly underneath (matching SongPadBottomBar).
                val showPlaybackOverlay = state.nowPlaying != null && !state.isTakeSelectionMode
                androidx.compose.animation.AnimatedVisibility(
                    visible = showPlaybackOverlay,
                    enter = slideInVertically(
                        animationSpec = tween(260, easing = FastOutSlowInEasing),
                        initialOffsetY = { it / 2 },
                    ) + fadeIn(tween(220, easing = FastOutSlowInEasing)),
                    exit = slideOutVertically(
                        animationSpec = tween(220, easing = FastOutSlowInEasing),
                        targetOffsetY = { it / 2 },
                    ) + fadeOut(tween(180, easing = FastOutSlowInEasing)),
                    modifier = Modifier.align(Alignment.BottomCenter),
                ) {
                    val c = SongPadTheme.colors
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(
                                Brush.verticalGradient(
                                    0.0f to Color.Transparent,
                                    0.35f to c.bg.copy(alpha = 0.25f),
                                    0.72f to c.bg.copy(alpha = 0.68f),
                                    1.0f to c.bg.copy(alpha = 0.94f),
                                ),
                            )
                            .padding(top = 18.dp),
                    ) {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(end = 18.dp, bottom = 2.dp),
                            contentAlignment = Alignment.CenterEnd,
                        ) {
                            if (!isCompactLandscape) {
                                androidx.compose.animation.AnimatedVisibility(
                                    visible = showPlaybackOverlay,
                                    enter = scaleIn(
                                        initialScale = 0.78f,
                                        animationSpec = spring(dampingRatio = 0.72f, stiffness = Spring.StiffnessMediumLow),
                                    ) + fadeIn(tween(220, easing = FastOutSlowInEasing)),
                                    exit = scaleOut(
                                        targetScale = 0.78f,
                                        animationSpec = tween(180, easing = FastOutSlowInEasing),
                                    ) + fadeOut(tween(180, easing = FastOutSlowInEasing)),
                                ) {
                                    RecordButton(
                                        isRecording = false,
                                        onClick = onRecord,
                                        size = 56.dp,
                                        haloWidth = 4.dp,
                                        modifier = Modifier.testTag("playback_quick_record_fab"),
                                    )
                                }
                            }
                        }

                        val np = state.nowPlaying ?: lastNowPlaying
                        if (np != null) {
                            val isPianoTake = np.take.type == TakeType.PIANO ||
                                np.take.type == TakeType.VOICE_PIANO ||
                                np.pianoTimeline.isNotEmpty
                            if (isPianoTake) {
                                PianoPlaybackDock(
                                    title = np.take.name,
                                    timeline = np.pianoTimeline,
                                    isPlaying = np.isPlaying,
                                    positionMs = np.positionMs,
                                    durationMs = np.durationMs,
                                    progress = np.progress,
                                    peaks = np.peaks,
                                    onPlayPause = { viewModel.togglePlayPause(np.take) },
                                    onSeek = viewModel::seekTo,
                                    onDismiss = viewModel::dismissPlayer,
                                    onSaveToNotes = {
                                        val text = np.pianoTimeline.formatForSongNote(np.take.name)
                                        if (text.isNotBlank()) {
                                            val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                                            cm?.setPrimaryClip(ClipData.newPlainText("Piano Notes", text))
                                        }
                                    },
                                    saveToNotesFeedback = "Copied ✓",
                                    onAuditionNote = viewModel::auditionPianoNote,
                                    onStopAudition = viewModel::stopPianoAudition,
                                )
                            } else {
                                RibbonPlayer(
                                    title = np.take.name,
                                    subtitle = np.take.type.label(),
                                    isPlaying = np.isPlaying,
                                    progress = np.progress,
                                    positionLabel = "${DurationFormat.mmss(np.positionMs)} / ${DurationFormat.mmss(np.durationMs)}",
                                    peaks = np.peaks,
                                    onPlayPause = { viewModel.togglePlayPause(np.take) },
                                    onSeek = viewModel::seekTo,
                                    onDismiss = viewModel::dismissPlayer,
                                )
                            }
                        }
                    }
                }
            }

            AnimatedVisibility(
                visible = state.isTakeSelectionMode,
                enter = slideInVertically(
                    animationSpec = tween(260, easing = FastOutSlowInEasing),
                    initialOffsetY = { it },
                ) + fadeIn(tween(220, easing = FastOutSlowInEasing)),
                exit = slideOutVertically(
                    animationSpec = tween(220, easing = FastOutSlowInEasing),
                    targetOffsetY = { it },
                ) + fadeOut(tween(180, easing = FastOutSlowInEasing)),
            ) {
                BatchTakeSelectionBottomBar(
                    selectedCount = state.selectedTakeIds.size,
                    onCancel = viewModel::exitTakeSelectionMode,
                    onDelete = viewModel::requestDeleteSelectedTakes,
                )
            }
        }
    }

    when (val sh = sheet) {
        LibrarySheet.None -> Unit
        LibrarySheet.SortOptions -> SongPadBottomSheet(
            onDismiss = viewModel::closeSheet,
            title = "Sort songs",
            subtitle = "Choose how your library is ordered.",
        ) {
            SheetOptionGroup {
                LibrarySortOrder.entries.forEachIndexed { index, order ->
                    val isSelected = state.sortOrder == order
                    SheetOptionRow(
                        label = order.label,
                        leadingIcon = Icons.Outlined.SortByAlpha,
                        meta = if (isSelected) "Active" else null,
                        accent = isSelected,
                        grouped = true,
                        showTopDivider = index > 0,
                        onClick = { viewModel.setSortOrder(order) },
                        modifier = Modifier.testTag("sort_option_${order.name}"),
                    )
                }
            }
        }
        is LibrarySheet.UnfiledTakeOptions -> {
            val isPlaying = state.nowPlaying?.take?.id == sh.take.id && state.nowPlaying?.isPlaying == true
            SongPadBottomSheet(
                onDismiss = viewModel::closeSheet,
                title = sh.take.name,
                subtitle = "${sh.take.type.label()} · ${DurationFormat.mmss(sh.take.durationMs)} · ${sh.take.meta.createdAt.relativeTimeLabel()}",
            ) {
                SheetOptionGroup {
                    SheetOptionRow(
                        label = if (isPlaying) "Pause" else "Play",
                        leadingIcon = if (isPlaying) Icons.Outlined.Pause else Icons.Outlined.PlayArrow,
                        accent = isPlaying,
                        grouped = true,
                        onClick = { viewModel.togglePlayPause(sh.take); viewModel.closeSheet() },
                    )
                    SheetOptionRow(
                        label = "Add to a song…",
                        leadingIcon = Icons.Outlined.PlaylistAdd,
                        accent = true,
                        grouped = true,
                        showTopDivider = true,
                        onClick = { viewModel.openAssignSheet(sh.take) },
                    )
                }
                Spacer(Modifier.height(4.dp))
                SheetOptionGroup {
                    SheetOptionRow(
                        label = "Rename",
                        leadingIcon = Icons.Outlined.Edit,
                        grouped = true,
                        onClick = { viewModel.openRenameUnfiledTake(sh.take) },
                    )
                    SheetOptionRow(
                        label = "Duplicate",
                        leadingIcon = Icons.Outlined.ContentCopy,
                        grouped = true,
                        showTopDivider = true,
                        onClick = { viewModel.duplicateUnfiledTake(sh.take.id) },
                    )
                    SheetOptionRow(
                        label = "Select multiple…",
                        leadingIcon = Icons.Outlined.Checklist,
                        grouped = true,
                        showTopDivider = true,
                        onClick = { viewModel.enterTakeSelectionMode(sh.take.id) },
                        modifier = Modifier.testTag("unfiled_take_options_select_multiple"),
                    )
                }
                Spacer(Modifier.height(4.dp))
                SheetOptionRow(
                    label = "Delete take",
                    leadingIcon = Icons.Outlined.Delete,
                    destructive = true,
                    onClick = { viewModel.requestDeleteTake(sh.take) },
                )
            }
        }
        is LibrarySheet.AssignTake -> SongPadBottomSheet(
            onDismiss = viewModel::closeSheet,
            title = "Add to song",
            subtitle = "${sh.take.name} · ${DurationFormat.mmss(sh.take.durationMs)} · ${sh.take.type.label()}",
        ) {
            SheetOptionRow(
                label = "Create a new song from this take",
                leadingIcon = Icons.Outlined.Add,
                onClick = { viewModel.openNewSongForTake(sh.take) },
                accent = true,
            )
            if (sh.songs.isNotEmpty()) {
                Spacer(Modifier.height(4.dp))
                SheetOptionGroup {
                    sh.songs.forEachIndexed { index, song ->
                        SheetOptionRow(
                            label = song.name,
                            leadingIcon = SongPadIcons.MusicNote,
                            meta = "${song.takeCount} take${if (song.takeCount == 1) "" else "s"}",
                            grouped = true,
                            showTopDivider = index > 0,
                            onClick = { viewModel.assignTake(sh.take.id, song.id) },
                        )
                    }
                }
            }
            Spacer(Modifier.height(4.dp))
            SheetOptionRow(
                label = "Delete take",
                leadingIcon = Icons.Outlined.Delete,
                destructive = true,
                onClick = { viewModel.requestDeleteTake(sh.take) },
            )
        }
        is LibrarySheet.NewSongForTake -> TextInputDialog(
            title = "New song",
            label = "Song name",
            initialValue = "",
            confirmLabel = "Create",
            onConfirm = { name -> viewModel.createSongForTake(name, sh.take.id, onOpenSong) },
            onDismiss = viewModel::closeSheet,
        )
        is LibrarySheet.RenameUnfiledTake -> TextInputDialog(
            title = "Rename take",
            label = "Take name",
            initialValue = sh.take.name,
            confirmLabel = "Rename",
            onConfirm = { name -> viewModel.renameUnfiledTake(sh.take.id, name) },
            onDismiss = viewModel::closeSheet,
        )
        is LibrarySheet.ConfirmDeleteTake -> ConfirmDialog(
            title = "Delete \"${sh.take.name}\"?",
            body = "The take is removed from your library. Its file is purged after 7 days.",
            confirmLabel = "Delete",
            onConfirm = { viewModel.deleteTake(sh.take.id) },
            onDismiss = viewModel::closeSheet,
        )
        is LibrarySheet.ConfirmDeleteTakes -> {
            val count = sh.takes.size
            ConfirmDialog(
                title = "Delete $count take${if (count == 1) "" else "s"}?",
                body = "Selected takes are removed from your library. Their files are purged after 7 days.",
                confirmLabel = "Delete $count",
                onConfirm = viewModel::confirmDeleteSelectedTakes,
                onDismiss = viewModel::closeSheet,
            )
        }
        is LibrarySheet.UnfiledLyricsOptions -> SongPadBottomSheet(
            onDismiss = viewModel::closeSheet,
            title = sh.document.name,
            subtitle = "Unfiled lyrics · ${sh.document.nonEmptySectionCount.coerceAtLeast(1)} section${if (sh.document.nonEmptySectionCount.coerceAtLeast(1) == 1) "" else "s"}",
        ) {
            SheetOptionGroup {
                SheetOptionRow(
                    label = "Edit lyrics",
                    leadingIcon = Icons.Outlined.Edit,
                    grouped = true,
                    onClick = { viewModel.openStandaloneLyrics(sh.document.id) },
                )
                SheetOptionRow(
                    label = "Add to a song…",
                    leadingIcon = Icons.Outlined.PlaylistAdd,
                    accent = true,
                    grouped = true,
                    showTopDivider = true,
                    onClick = { viewModel.openAssignLyricsSheet(sh.document) },
                )
                SheetOptionRow(
                    label = "Rename lyrics",
                    leadingIcon = Icons.Outlined.Edit,
                    grouped = true,
                    showTopDivider = true,
                    onClick = { viewModel.openRenameStandaloneLyrics(sh.document, returnToEditor = false) },
                )
            }
            Spacer(Modifier.height(4.dp))
            SheetOptionRow(
                label = "Delete lyrics",
                leadingIcon = Icons.Outlined.Delete,
                destructive = true,
                onClick = { viewModel.requestDeleteStandaloneLyrics(sh.document) },
            )
        }
        is LibrarySheet.AssignLyrics -> SongPadBottomSheet(
            onDismiss = viewModel::closeSheet,
            title = "Add to song",
            subtitle = "${sh.document.name} · ${sh.document.nonEmptySectionCount} section${if (sh.document.nonEmptySectionCount == 1) "" else "s"}",
        ) {
            SheetOptionRow(
                label = "Create a new song from these lyrics",
                leadingIcon = Icons.Outlined.Add,
                onClick = { viewModel.openNewSongForLyrics(sh.document) },
                accent = true,
            )
            if (sh.songs.isNotEmpty()) {
                Spacer(Modifier.height(4.dp))
                SheetOptionGroup {
                    sh.songs.forEachIndexed { index, song ->
                        SheetOptionRow(
                            label = song.name,
                            leadingIcon = SongPadIcons.MusicNote,
                            meta = "${song.sectionCount} section${if (song.sectionCount == 1) "" else "s"}",
                            grouped = true,
                            showTopDivider = index > 0,
                            onClick = { viewModel.assignLyrics(sh.document.id, song.id) },
                        )
                    }
                }
            }
            Spacer(Modifier.height(4.dp))
            SheetOptionRow(
                label = "Delete lyrics",
                leadingIcon = Icons.Outlined.Delete,
                destructive = true,
                onClick = { viewModel.requestDeleteStandaloneLyrics(sh.document) },
            )
        }
        is LibrarySheet.NewSongForLyrics -> TextInputDialog(
            title = "New song",
            label = "Song name",
            initialValue = "",
            confirmLabel = "Create",
            onConfirm = { name -> viewModel.createSongForLyrics(name, sh.document.id, onOpenSong) },
            onDismiss = viewModel::closeSheet,
        )
        is LibrarySheet.EditStandaloneLyrics -> {
            val doc by viewModel.observeStandaloneLyrics(sh.documentId).collectAsStateWithLifecycle(initialValue = null)
            doc?.let { currentDoc ->
                StandaloneLyricsEditorSheet(
                    document = currentDoc,
                    onEditSection = viewModel::editStandaloneSection,
                    onAddSection = { viewModel.insertStandaloneSection(currentDoc.id, SectionTag.VERSE, null) },
                    onDeleteSection = viewModel::deleteStandaloneSection,
                    onAssignToSong = { viewModel.openAssignLyricsSheet(currentDoc) },
                    onRename = { viewModel.openRenameStandaloneLyrics(currentDoc, returnToEditor = true) },
                    onDelete = { viewModel.requestDeleteStandaloneLyrics(currentDoc) },
                    onDismiss = viewModel::closeSheet,
                )
            }
        }
        is LibrarySheet.RenameStandaloneLyrics -> TextInputDialog(
            title = "Rename lyrics",
            label = "Lyrics name",
            initialValue = sh.document.name,
            confirmLabel = "Rename",
            onConfirm = { name -> viewModel.renameStandaloneLyrics(sh.document.id, name, returnToEditor = sh.returnToEditor) },
            onDismiss = viewModel::closeSheet,
        )
        is LibrarySheet.ConfirmDeleteStandaloneLyrics -> ConfirmDialog(
            title = "Delete \"${sh.document.name}\"?",
            body = "These standalone lyrics will be removed from your library.",
            confirmLabel = "Delete",
            onConfirm = { viewModel.deleteStandaloneLyrics(sh.document.id) },
            onDismiss = viewModel::closeSheet,
        )
        is LibrarySheet.SongOptions -> {
            val isFinished = sh.song.status == SongStatus.FINISHED
            val isArchived = sh.song.status == SongStatus.ARCHIVED
            SongPadBottomSheet(
                onDismiss = viewModel::closeSheet,
                title = sh.song.name,
            ) {
                SheetOptionGroup {
                    SheetOptionRow(
                        label = "Rename",
                        leadingIcon = Icons.Outlined.Edit,
                        grouped = true,
                        onClick = { viewModel.openRenameSong(sh.song) },
                    )
                    SheetOptionRow(
                        label = if (sh.song.isFavorite) "Remove from favorites" else "Add to favorites",
                        leadingIcon = if (sh.song.isFavorite) Icons.Outlined.Star else Icons.Outlined.StarOutline,
                        accent = sh.song.isFavorite,
                        grouped = true,
                        showTopDivider = true,
                        onClick = { viewModel.toggleFavorite(sh.song.id); viewModel.closeSheet() },
                    )
                    SheetOptionRow(
                        label = if (isFinished) "Reopen as Ongoing" else "Mark as Finished",
                        leadingIcon = if (isFinished) Icons.Outlined.Replay else Icons.Outlined.CheckCircle,
                        grouped = true,
                        showTopDivider = true,
                        onClick = { viewModel.toggleFinished(sh.song) },
                    )
                    SheetOptionRow(
                        label = SongStatusTransitions.archiveActionLabel(sh.song.status),
                        leadingIcon = if (isArchived) Icons.Outlined.Unarchive else Icons.Outlined.Archive,
                        grouped = true,
                        showTopDivider = true,
                        onClick = { viewModel.toggleArchived(sh.song) },
                    )
                }
                Spacer(Modifier.height(4.dp))
                SheetOptionRow(
                    label = "Delete song",
                    leadingIcon = Icons.Outlined.Delete,
                    destructive = true,
                    onClick = { viewModel.requestDeleteSong(sh.song) },
                )
            }
        }
        is LibrarySheet.RenameSong -> TextInputDialog(
            title = "Rename song",
            label = "Song name",
            initialValue = sh.song.name,
            confirmLabel = "Rename",
            onConfirm = { name -> viewModel.renameSong(sh.song.id, name) },
            onDismiss = viewModel::closeSheet,
        )
        is LibrarySheet.ConfirmDeleteSong -> ConfirmDialog(
            title = "Delete \"${sh.song.name}\"?",
            body = "Takes, lyrics and notes go with it. Files are purged after 7 days.",
            confirmLabel = "Delete song",
            onConfirm = { viewModel.deleteSong(sh.song.id) },
            onDismiss = viewModel::closeSheet,
        )
        is LibrarySheet.Import -> ImportBottomSheet(
            title = "Import to SongPad",
            subtitle = "Restore exported songs (.zip, .songpad, .bin), or bring in audio recordings and .txt lyrics.",
            allowBundle = true,
            isBusy = sh.isBusy,
            statusTitle = sh.statusTitle,
            statusBody = sh.statusBody,
            isError = sh.isError,
            onPickBundleOrAny = { importPicker.launch(arrayOf("*/*")) },
            onPickAudio = { importPicker.launch(arrayOf("audio/*", "application/ogg", "application/flac", "*/*")) },
            onPickLyrics = { importPicker.launch(arrayOf("text/*", "*/*")) },
            primaryActionLabel = if (sh.importedSongId != null) "Open imported song" else null,
            onPrimaryAction = if (sh.importedSongId != null) {
                {
                    val id = sh.importedSongId
                    viewModel.closeSheet()
                    onOpenSong(id)
                }
            } else null,
            onDismiss = viewModel::closeSheet,
        )
    }
}

internal fun Context.resolveDisplayName(uri: Uri): String? = runCatching {
    contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
        if (cursor.moveToFirst()) cursor.getString(0) else null
    }
}.getOrNull() ?: uri.lastPathSegment

@Composable
private fun StandaloneLyricsEditorSheet(
    document: LyricsDocument,
    onEditSection: (String, String) -> Unit,
    onAddSection: () -> Unit,
    onDeleteSection: (String) -> Unit,
    onAssignToSong: () -> Unit,
    onRename: () -> Unit,
    onDelete: () -> Unit,
    onDismiss: () -> Unit,
) {
    val c = SongPadTheme.colors
    val sorted = remember(document) { document.sections.sortedBy { it.sortOrder } }
    val focusManager = LocalFocusManager.current
    val isImeVisible = WindowInsets.ime.getBottom(LocalDensity.current) > 0

    var focusedSectionId by remember { mutableStateOf<String?>(null) }
    var imeWasVisible by remember { mutableStateOf(false) }
    var knownSectionIds by remember { mutableStateOf<Set<String>?>(null) }
    var autoFocusSectionId by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(isImeVisible) {
        if (imeWasVisible && !isImeVisible) {
            focusedSectionId = null
            focusManager.clearFocus()
        }
        imeWasVisible = isImeVisible
    }

    LaunchedEffect(sorted.map { it.id }) {
        val currentIds = sorted.map { it.id }.toSet()
        val prev = knownSectionIds
        if (prev != null && currentIds.size > prev.size) {
            val addedId = sorted.lastOrNull { it.id !in prev }?.id
            if (addedId != null) {
                focusedSectionId = addedId
                autoFocusSectionId = addedId
            }
        }
        knownSectionIds = currentIds
    }

    val displaySections = remember(sorted, focusedSectionId) {
        val active = sorted.firstOrNull { it.id == focusedSectionId }
        if (active != null) {
            listOf(active) + sorted.filterNot { it.id == active.id }
        } else {
            sorted
        }
    }

    SongPadBottomSheet(
        onDismiss = onDismiss,
        title = document.name,
        subtitle = "Unfiled lyrics · ${document.nonEmptySectionCount} section${if (document.nonEmptySectionCount == 1) "" else "s"}",
    ) {
        Column(
            modifier = Modifier.fillMaxWidth().padding(bottom = 8.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            displaySections.forEach { sec ->
                key(sec.id) {
                    val isLevitated = focusedSectionId == sec.id
                    val isDimmed = focusedSectionId != null && !isLevitated
                    var text by remember(sec.id) { mutableStateOf(sec.bodyText) }
                    LaunchedEffect(sec.bodyText) {
                        if (!isLevitated && text != sec.bodyText) {
                            text = sec.bodyText
                        }
                    }
                    val focusRequester = remember { FocusRequester() }
                    LaunchedEffect(autoFocusSectionId == sec.id) {
                        if (autoFocusSectionId == sec.id) {
                            runCatching { focusRequester.requestFocus() }
                            autoFocusSectionId = null
                        }
                    }
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = c.bg,
                        border = BorderStroke(if (isLevitated) 1.5.dp else 1.dp, if (isLevitated) c.accent else c.divider),
                        shadowElevation = if (isLevitated) 4.dp else 0.dp,
                        modifier = Modifier
                            .fillMaxWidth()
                            .alpha(if (isDimmed) 0.45f else 1f),
                    ) {
                        Column(Modifier.padding(12.dp)) {
                            Row(
                                modifier = Modifier.fillMaxWidth().padding(bottom = 4.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween,
                            ) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                ) {
                                    TagChip(text = sec.displayLabel, tone = TagTone.Accent)
                                    if (isLevitated) {
                                        Text(
                                            text = "ACTIVE",
                                            style = MaterialTheme.typography.labelSmall.copy(
                                                fontWeight = FontWeight.Bold,
                                                fontSize = 10.sp,
                                                letterSpacing = 0.8.sp,
                                            ),
                                            color = c.accent,
                                        )
                                    }
                                }
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                                ) {
                                    if (isLevitated) {
                                        Surface(
                                            onClick = {
                                                focusedSectionId = null
                                                focusManager.clearFocus()
                                            },
                                            shape = RoundedCornerShape(Radii.pill),
                                            color = c.accent,
                                            contentColor = c.onAccent,
                                        ) {
                                            Text(
                                                text = "Done",
                                                style = MaterialTheme.typography.labelSmall.copy(
                                                    fontWeight = FontWeight.SemiBold,
                                                    fontSize = 11.sp,
                                                ),
                                                modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
                                            )
                                        }
                                    }
                                    if (sorted.size > 1) {
                                        Surface(
                                            onClick = { onDeleteSection(sec.id) },
                                            shape = CircleShape,
                                            color = Color.Transparent,
                                            modifier = Modifier.size(24.dp),
                                        ) {
                                            Box(contentAlignment = Alignment.Center) {
                                                Icon(Icons.Filled.Close, "Delete section", tint = c.textTertiary, modifier = Modifier.size(14.dp))
                                            }
                                        }
                                    }
                                }
                            }
                            BasicTextField(
                                value = text,
                                onValueChange = { text = it; onEditSection(sec.id, it) },
                                textStyle = MaterialTheme.typography.bodyMedium.copy(
                                    color = c.text,
                                    fontSize = 14.sp,
                                    lineHeight = 20.sp,
                                ),
                                cursorBrush = SolidColor(c.accent),
                                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
                                minLines = if (isLevitated) 3 else 2,
                                maxLines = if (isLevitated) 6 else Int.MAX_VALUE,
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .heightIn(min = 40.dp)
                                    .focusRequester(focusRequester)
                                    .onFocusChanged { focusState ->
                                        if (focusState.isFocused) {
                                            focusedSectionId = sec.id
                                        }
                                    },
                                decorationBox = { inner ->
                                    Box(Modifier.fillMaxWidth()) {
                                        if (text.isEmpty()) {
                                            Text(
                                                text = "Write lyrics…",
                                                style = MaterialTheme.typography.bodyMedium.copy(fontSize = 14.sp),
                                                color = c.textTertiary,
                                            )
                                        }
                                        inner()
                                    }
                                },
                            )
                        }
                    }
                }
            }
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                SecondaryButton(
                    text = "+ Section",
                    onClick = {
                        focusManager.clearFocus()
                        focusedSectionId = null
                        onAddSection()
                    },
                )
                PrimaryButton(text = "Add to a song", onClick = onAssignToSong, compact = true)
            }
            SheetOptionRow(label = "Rename lyrics", onClick = onRename)
            SheetOptionRow(label = "Delete lyrics", destructive = true, onClick = onDelete)
        }
    }
}

@Composable
private fun InlineSearchResultsList(
    query: String,
    results: SearchResults?,
    onOpenSong: (String) -> Unit,
    onOpenLyrics: (String, String) -> Unit,
    onOpenStandaloneLyrics: (String) -> Unit = {},
    onOpenNotes: (String, String) -> Unit,
    onOpenTakes: (String, String) -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = SongPadTheme.colors
    if (results == null) {
        Box(modifier.fillMaxSize().padding(Spacing.screen), contentAlignment = Alignment.TopCenter) {
            Text("Searching…", color = c.textSecondary, style = MaterialTheme.typography.bodyMedium)
        }
        return
    }
    if (results.isEmpty) {
        EmptyState(
            icon = Icons.Filled.Search,
            title = "Nothing matched \"$query\"",
            body = "Try another word — search checks song names, lyrics, notes, and takes.",
            modifier = modifier,
        )
        return
    }
    LazyColumn(
        modifier = modifier.fillMaxWidth(),
        contentPadding = PaddingValues(horizontal = Spacing.screen, vertical = Spacing.sm),
        verticalArrangement = Arrangement.spacedBy(Spacing.cardGap),
    ) {
        if (results.songs.isNotEmpty()) {
            item { SectionHeader("Songs") }
            items(results.songs, key = { "s-" + it.songId }) { m ->
                SearchResultCard(
                    badge = "Song",
                    badgeTone = TagTone.Accent,
                    title = m.name,
                    snippet = highlightSnippet(m.snippet, c.accent),
                    onClick = { onOpenSong(m.songId) },
                )
            }
        }
        if (results.lyrics.isNotEmpty()) {
            item { SectionHeader("Lyrics") }
            items(results.lyrics, key = { "l-" + it.sectionId }) { m ->
                SearchResultCard(
                    badge = m.label,
                    badgeTone = TagTone.Accent2,
                    title = if (m.songId.isEmpty()) "Unfiled lyrics" else "Lyric section",
                    snippet = highlightSnippet(m.snippet, c.accent),
                    onClick = {
                        if (m.songId.isNotEmpty()) {
                            onOpenLyrics(m.songId, m.sectionId)
                        } else if (m.documentId.isNotEmpty()) {
                            onOpenStandaloneLyrics(m.documentId)
                        }
                    },
                )
            }
        }
        if (results.notes.isNotEmpty()) {
            item { SectionHeader("Notes") }
            items(results.notes, key = { "n-" + it.noteId }) { m ->
                SearchResultCard(
                    badge = "Note",
                    badgeTone = TagTone.Neutral,
                    title = "Song note",
                    snippet = highlightSnippet(m.snippet, c.accent),
                    onClick = { onOpenNotes(m.songId, m.noteId) },
                )
            }
        }
        if (results.takes.isNotEmpty()) {
            item { SectionHeader("Takes") }
            items(results.takes, key = { "t-" + it.takeId }) { m ->
                SearchResultCard(
                    badge = "Take",
                    badgeTone = TagTone.Accent,
                    title = m.name,
                    snippet = highlightSnippet(m.snippet, c.accent),
                    onClick = { val sid = m.songId; if (sid != null) onOpenTakes(sid, m.takeId) },
                )
            }
        }
        item { Spacer(Modifier.height(Spacing.xxxl)) }
    }
}

@Composable
private fun SearchResultCard(
    badge: String,
    badgeTone: TagTone,
    title: String,
    snippet: AnnotatedString,
    onClick: () -> Unit,
) {
    val c = SongPadTheme.colors
    Surface(
        onClick = onClick,
        shape = RoundedCornerShape(Radii.card),
        color = c.surface,
        border = BorderStroke(1.dp, c.divider),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                TagChip(text = badge, tone = badgeTone)
                Text(
                    text = title,
                    style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.SemiBold),
                    color = c.text,
                )
            }
            if (snippet.text.isNotBlank() && !snippet.text.equals(title, ignoreCase = true)) {
                Text(
                    text = snippet,
                    style = MaterialTheme.typography.bodySmall.copy(lineHeight = 18.sp),
                    color = c.textSecondary,
                    maxLines = 2,
                )
            }
        }
    }
}

private fun highlightSnippet(snippet: String, highlight: androidx.compose.ui.graphics.Color): AnnotatedString = buildAnnotatedString {
    val openTag = "<b>"
    val closeTag = "</b>"
    var i = 0
    while (i < snippet.length) {
        val open = snippet.indexOf(openTag, i)
        if (open < 0) {
            append(snippet.substring(i))
            break
        }
        if (open > i) append(snippet.substring(i, open))
        val close = snippet.indexOf(closeTag, open + openTag.length)
        if (close < 0) {
            pushStyle(SpanStyle(color = highlight, fontWeight = FontWeight.Bold))
            append(snippet.substring(open + openTag.length))
            pop()
            break
        }
        pushStyle(SpanStyle(color = highlight, fontWeight = FontWeight.Bold))
        append(snippet.substring(open + openTag.length, close))
        pop()
        i = close + closeTag.length
    }
}

@Composable
private fun PlaybackErrorBanner(
    message: String,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = SongPadTheme.colors
    Surface(
        shape = RoundedCornerShape(Radii.card),
        color = c.recordSoft,
        border = BorderStroke(1.dp, c.destructive),
        modifier = modifier.fillMaxWidth(),
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Text(
                text = message,
                style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.Medium),
                color = c.destructive,
                modifier = Modifier.weight(1f),
            )
            Surface(
                onClick = onDismiss,
                shape = CircleShape,
                color = Color.Transparent,
                modifier = Modifier.size(28.dp),
            ) {
                Box(contentAlignment = Alignment.Center) {
                    Icon(
                        imageVector = Icons.Filled.Close,
                        contentDescription = "Dismiss playback error",
                        tint = c.destructive,
                        modifier = Modifier.size(16.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun RecoveryBanner(state: AudioRecoveryManager.RecoveryState, vm: LibraryViewModel) {
    val c = SongPadTheme.colors
    when (state) {
        AudioRecoveryManager.RecoveryState.None -> Unit
        is AudioRecoveryManager.RecoveryState.Prompt -> {
            val count = state.orphans.count { !it.isNoise }
            val totalMs = state.orphans.sumOf { it.durationMs }
            Surface(
                shape = RoundedCornerShape(Radii.card),
                color = c.surface,
                border = BorderStroke(1.dp, c.divider),
                modifier = Modifier.fillMaxWidth().padding(horizontal = Spacing.screen, vertical = Spacing.xs),
            ) {
                Column(Modifier.padding(16.dp)) {
                    Text(
                        if (count == 1) "We recovered ${DurationFormat.mmss(totalMs)} of an unfinished recording. Keep it?"
                        else "We recovered $count unfinished recordings (${DurationFormat.mmss(totalMs)} total). Keep them?",
                        style = MaterialTheme.typography.bodyMedium,
                        color = c.text,
                    )
                    Spacer(Modifier.height(Spacing.sm))
                    Row {
                        PrimaryButton("Keep", onClick = vm::keepRecovered)
                        Spacer(Modifier.width(Spacing.sm))
                        SecondaryButton("Discard", onClick = vm::requestDiscardRecovered, destructive = true)
                    }
                }
            }
        }
        AudioRecoveryManager.RecoveryState.Restoring -> Text("Restoring…", Modifier.padding(horizontal = Spacing.screen, vertical = Spacing.sm), color = c.textSecondary)
        is AudioRecoveryManager.RecoveryState.Restored -> Row(
            Modifier.fillMaxWidth().padding(horizontal = Spacing.screen, vertical = Spacing.sm),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                if (state.takeIds.isEmpty()) "Nothing worth keeping was found." else "Recovered as unassigned takes.",
                Modifier.weight(1f),
                color = c.textSecondary,
                style = MaterialTheme.typography.bodyMedium,
            )
            SecondaryButton("OK", onClick = vm::dismissRecovered)
        }
        is AudioRecoveryManager.RecoveryState.DiscardConfirm -> ConfirmDialog(
            title = "Discard unsaved recording?",
            body = "This deletes ${DurationFormat.mmss(state.orphans.sumOf { it.durationMs })} of audio permanently.",
            confirmLabel = "Discard",
            onConfirm = vm::confirmDiscardRecovered,
            onDismiss = vm::cancelDiscardRecovered,
        )
    }
}

@Composable
private fun CompactLandscapeLibraryHeader(
    hasUnreadReminders: Boolean,
    selectedFilter: LibraryFilter,
    sortOrder: LibrarySortOrder,
    onOpenSort: () -> Unit,
    onSelectFilter: (LibraryFilter) -> Unit,
    onSearchClick: () -> Unit,
    onOpenReminders: () -> Unit,
    onOpenSettings: () -> Unit,
) {
    val c = SongPadTheme.colors
    val isCustomSort = sortOrder != LibrarySortOrder.LAST_UPDATED
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = Spacing.screen, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        SongPadBrandTile(
            size = 32.dp,
            modifier = Modifier.testTag("library_brand_badge"),
        )
        Text(
            text = "Songs",
            style = MaterialTheme.typography.headlineSmall.copy(
                fontFamily = SongPadFonts.heading,
                fontSize = 20.sp,
                lineHeight = 24.sp,
            ),
            color = c.text,
            maxLines = 1,
        )
        // Inline Sort + Scrollable Filter Pills
        Surface(
            onClick = onOpenSort,
            shape = CircleShape,
            color = if (isCustomSort) c.accentSoft else Color.Transparent,
            contentColor = if (isCustomSort) c.accent else c.text.copy(alpha = 0.78f),
            border = BorderStroke(1.dp, if (isCustomSort) c.accent.copy(alpha = 0.45f) else c.divider),
            modifier = Modifier
                .size(30.dp)
                .testTag("library_sort_button"),
        ) {
            Box(contentAlignment = Alignment.Center) {
                Icon(
                    imageVector = Icons.Filled.SwapVert,
                    contentDescription = "Sort songs (${sortOrder.label})",
                    modifier = Modifier.size(16.dp),
                )
            }
        }
        Row(
            modifier = Modifier
                .weight(1f)
                .horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            LibraryFilter.entries.forEach { f ->
                FilterPill(
                    text = f.label(),
                    selected = selectedFilter == f,
                    onClick = { onSelectFilter(f) },
                    modifier = Modifier.testTag("library_filter_${f.name}"),
                )
            }
        }
        HeaderActionCluster(
            onSearchClick = onSearchClick,
            onRemindersClick = onOpenReminders,
            onSettingsClick = onOpenSettings,
            hasUnreadReminders = hasUnreadReminders,
            searchActive = false,
        )
    }
}

@Composable
private fun LibraryHeader(
    hasUnreadReminders: Boolean,
    searchActive: Boolean,
    onSearchClick: () -> Unit,
    onOpenReminders: () -> Unit,
    onOpenSettings: () -> Unit,
) {
    val c = SongPadTheme.colors
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = Spacing.screen, end = Spacing.screen, top = 16.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        SongPadBrandTile(
            size = 40.dp,
            modifier = Modifier.testTag("library_brand_badge"),
        )
        Text(
            text = "Songs",
            style = MaterialTheme.typography.headlineMedium.copy(
                fontFamily = SongPadFonts.heading,
                fontSize = 25.sp,
                lineHeight = 29.sp,
            ),
            color = c.text,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        HeaderActionCluster(
            onSearchClick = onSearchClick,
            onRemindersClick = onOpenReminders,
            onSettingsClick = onOpenSettings,
            hasUnreadReminders = hasUnreadReminders,
            searchActive = searchActive,
        )
    }
}

@Composable
private fun LibraryFilterSortRow(
    selectedFilter: LibraryFilter,
    sortOrder: LibrarySortOrder,
    onOpenSort: () -> Unit,
    onSelectFilter: (LibraryFilter) -> Unit,
) {
    val c = SongPadTheme.colors
    val isCustomSort = sortOrder != LibrarySortOrder.LAST_UPDATED
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Spacer(Modifier.width(Spacing.screen))
        Surface(
            onClick = onOpenSort,
            shape = CircleShape,
            color = if (isCustomSort) c.accentSoft else Color.Transparent,
            contentColor = if (isCustomSort) c.accent else c.text.copy(alpha = 0.78f),
            border = BorderStroke(1.dp, if (isCustomSort) c.accent.copy(alpha = 0.45f) else c.divider),
            modifier = Modifier
                .size(34.dp)
                .testTag("library_sort_button"),
        ) {
            Box(contentAlignment = Alignment.Center) {
                Icon(
                    imageVector = Icons.Filled.SwapVert,
                    contentDescription = "Sort songs (${sortOrder.label})",
                    modifier = Modifier.size(18.dp),
                )
            }
        }
        Box(
            modifier = Modifier
                .padding(horizontal = 8.dp)
                .width(1.dp)
                .height(20.dp)
                .background(c.divider),
        )
        Row(
            modifier = Modifier
                .weight(1f)
                .horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            LibraryFilter.entries.forEach { f ->
                FilterPill(
                    text = f.label(),
                    selected = selectedFilter == f,
                    onClick = { onSelectFilter(f) },
                    modifier = Modifier.testTag("library_filter_${f.name}"),
                )
            }
            Spacer(Modifier.width(Spacing.screen))
        }
    }
}

@OptIn(ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)
@Composable
private fun LibrarySongCard(
    song: Song,
    hasActiveReminder: Boolean,
    onClick: () -> Unit,
    onToggleFavorite: () -> Unit,
    onMoreClick: () -> Unit,
) {
    val c = SongPadTheme.colors
    val shape = RoundedCornerShape(Radii.lg)
    val takeLabel = "${song.takeCount} take${if (song.takeCount == 1) "" else "s"}"
    val lyricLabel = if (song.sectionCount > 0) "${song.sectionCount} section${if (song.sectionCount == 1) "" else "s"}" else "No lyrics yet"
    Surface(
        shape = shape,
        color = c.surface,
        contentColor = c.text,
        shadowElevation = 2.dp,
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .combinedClickable(
                onClick = onClick,
                onLongClick = onMoreClick,
            ),
    ) {
        Column(
            modifier = Modifier.padding(horizontal = 16.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(9.dp),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Text(
                    text = song.name,
                    style = MaterialTheme.typography.titleMedium.copy(
                        fontFamily = SongPadFonts.heading,
                        fontWeight = FontWeight.Normal,
                        fontSize = 17.sp,
                        lineHeight = 21.sp,
                    ),
                    color = c.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                IconButton(
                    onClick = onToggleFavorite,
                    modifier = Modifier.size(32.dp),
                ) {
                    Icon(
                        imageVector = if (song.isFavorite) SongPadIcons.StarFilled else SongPadIcons.StarOutline,
                        contentDescription = if (song.isFavorite) "Remove from favorites" else "Add to favorites",
                        tint = if (song.isFavorite) c.accent else c.text.copy(alpha = 0.40f),
                        modifier = Modifier.size(18.dp),
                    )
                }
                IconButton(
                    onClick = onMoreClick,
                    modifier = Modifier.size(32.dp),
                ) {
                    Icon(
                        imageVector = SongPadIcons.MoreHoriz,
                        contentDescription = "More options for ${song.name}",
                        tint = c.text.copy(alpha = 0.55f),
                        modifier = Modifier.size(18.dp),
                    )
                }
            }
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth(),
            ) {
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                    modifier = Modifier.weight(1f),
                ) {
                    TagChip(takeLabel, tone = TagTone.Neutral)
                    TagChip(lyricLabel, tone = TagTone.Neutral)
                    TagChip(song.status.chipLabel(), tone = song.status.chipTone())
                    if (hasActiveReminder) {
                        ReminderBadgePill(modifier = Modifier.testTag("song_reminder_badge_${song.id}"))
                    }
                }
                Text(
                    text = song.updatedAt.relativeTimeLabel(),
                    style = MaterialTheme.typography.bodySmall.copy(fontSize = 11.sp),
                    color = c.text.copy(alpha = 0.50f),
                    maxLines = 1,
                )
            }
        }
    }
}

@Composable
private fun ReminderBadgePill(modifier: Modifier = Modifier) {
    val c = SongPadTheme.colors
    Row(
        modifier = modifier
            .background(c.accentSoft, RoundedCornerShape(Radii.tag))
            .padding(horizontal = 8.dp, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Icon(
            imageVector = SongPadIcons.Bell,
            contentDescription = "Has active reminder",
            tint = c.accent,
            modifier = Modifier.size(11.dp),
        )
        Text(
            text = "Reminder",
            style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.5.sp, fontWeight = FontWeight.Medium),
            color = c.accent800,
            maxLines = 1,
        )
    }
}

@Composable
private fun SongList(
    songs: List<Song>,
    unassigned: List<Take>,
    unassignedLyrics: List<LyricsDocument>,
    nowPlaying: NowPlaying?,
    filter: LibraryFilter,
    activeReminderSongIds: Set<String>,
    isTakeSelectionMode: Boolean,
    selectedTakeIds: Set<String>,
    onOpenSong: (String) -> Unit,
    vm: LibraryViewModel,
    modifier: Modifier,
) {
    val c = SongPadTheme.colors
    val isCompactLandscape = rememberIsCompactLandscape()
    val allUnfiledSelected = unassigned.isNotEmpty() && unassigned.all { it.id in selectedTakeIds }
    val targetBottomPadding = when {
        isTakeSelectionMode -> 16.dp
        nowPlaying != null -> if (isCompactLandscape) 82.dp else 168.dp
        else -> if (isCompactLandscape) 20.dp else 112.dp
    }
    val bottomPadding by animateDpAsState(
        targetValue = targetBottomPadding,
        animationSpec = tween(240, easing = FastOutSlowInEasing),
        label = "song_list_bottom_padding",
    )
    LazyColumn(
        modifier = modifier.fillMaxWidth(),
        contentPadding = PaddingValues(
            start = Spacing.screen,
            end = if (isCompactLandscape) 8.dp else Spacing.screen,
            top = 4.dp,
            bottom = bottomPadding,
        ),
        verticalArrangement = Arrangement.spacedBy(Spacing.cardGap),
    ) {
        if ((unassigned.isNotEmpty() || unassignedLyrics.isNotEmpty()) && filter == LibraryFilter.ALL) {
            item(key = "unassigned-container") {
                UnfiledTakesContainer(
                    headerAction = if (unassigned.isNotEmpty()) {
                        {
                            if (isTakeSelectionMode) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                ) {
                                    Text(
                                        text = "${selectedTakeIds.size} selected",
                                        style = MaterialTheme.typography.labelSmall.copy(
                                            fontWeight = FontWeight.SemiBold,
                                            fontSize = 11.sp,
                                        ),
                                        color = c.accent800,
                                        modifier = Modifier.testTag("unfiled_selection_count"),
                                    )
                                    Surface(
                                        onClick = vm::selectAllUnfiledTakes,
                                        shape = RoundedCornerShape(Radii.pill),
                                        color = if (allUnfiledSelected) c.accent else c.surface,
                                        contentColor = if (allUnfiledSelected) c.onAccent else c.accent800,
                                        modifier = Modifier.testTag("unfiled_select_all_button"),
                                    ) {
                                        Text(
                                            text = if (allUnfiledSelected) "Deselect all" else "Select all",
                                            style = MaterialTheme.typography.labelSmall.copy(
                                                fontWeight = FontWeight.SemiBold,
                                                fontSize = 11.sp,
                                            ),
                                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
                                        )
                                    }
                                }
                            } else {
                                Surface(
                                    onClick = { vm.enterTakeSelectionMode() },
                                    shape = RoundedCornerShape(Radii.pill),
                                    color = c.surface.copy(alpha = 0.72f),
                                    contentColor = c.accent800,
                                    modifier = Modifier.testTag("unfiled_select_mode_button"),
                                ) {
                                    Text(
                                        text = "Select",
                                        style = MaterialTheme.typography.labelSmall.copy(
                                            fontWeight = FontWeight.SemiBold,
                                            fontSize = 11.sp,
                                        ),
                                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
                                    )
                                }
                            }
                        }
                    } else null,
                ) {
                    unassigned.forEach { take ->
                        UnfiledTakeRow(
                            name = take.name,
                            metaLine = "${DurationFormat.mmss(take.durationMs)} · ${take.type.label()} · ${take.meta.createdAt.relativeTimeLabel()}",
                            isPlaying = nowPlaying?.take?.id == take.id && nowPlaying.isPlaying,
                            onPlayPause = { vm.togglePlayPause(take) },
                            onAssignToSong = { vm.openAssignSheet(take) },
                            onMoreClick = { vm.openUnfiledTakeOptions(take) },
                            onLongClick = { vm.openUnfiledTakeOptions(take) },
                            selectionMode = isTakeSelectionMode,
                            selected = take.id in selectedTakeIds,
                            onSelect = { vm.toggleTakeSelection(take.id) },
                            modifier = Modifier.testTag("unfiled_take_row_${take.id}"),
                        )
                    }
                    if (!isTakeSelectionMode) {
                        unassignedLyrics.forEach { doc ->
                            val sectionCount = doc.nonEmptySectionCount.coerceAtLeast(1)
                            val sectionLabel = "$sectionCount section${if (sectionCount == 1) "" else "s"}"
                            val snippet = doc.previewSnippet
                            val metaLine = buildString {
                                append(sectionLabel)
                                if (snippet.isNotEmpty()) append(" · \"$snippet\"")
                                append(" · ")
                                append(doc.meta.updatedAt.relativeTimeLabel())
                            }
                            UnfiledLyricsRow(
                                name = doc.name,
                                metaLine = metaLine,
                                onClick = { vm.openStandaloneLyrics(doc.id) },
                                onAssignToSong = { vm.openAssignLyricsSheet(doc) },
                                onMoreClick = { vm.openUnfiledLyricsOptions(doc) },
                                onLongClick = { vm.openUnfiledLyricsOptions(doc) },
                            )
                        }
                    }
                }
            }
        }
        if (songs.isEmpty()) {
            item {
                Box(Modifier.fillMaxWidth().padding(vertical = 32.dp), contentAlignment = Alignment.Center) {
                    Text(
                        if (filter == LibraryFilter.REMINDERS) "No songs with active reminders yet."
                        else "No ${filter.label().lowercase()} songs yet.",
                        color = c.textSecondary,
                        style = MaterialTheme.typography.bodyMedium,
                    )
                }
            }
        }
        items(songs, key = { it.id }) { song ->
            LibrarySongCard(
                song = song,
                hasActiveReminder = song.id in activeReminderSongIds,
                onClick = { onOpenSong(song.id) },
                onToggleFavorite = { vm.toggleFavorite(song.id) },
                onMoreClick = { vm.openSongOptions(song) },
            )
        }
        item { Spacer(Modifier.height(Spacing.xxxl)) }
    }
}

internal fun SongFilter.label() = when (this) {
    SongFilter.ALL -> "All"; SongFilter.FAVORITES -> "Favorites"; SongFilter.ONGOING -> "Ongoing"; SongFilter.FINISHED -> "Finished"; SongFilter.ARCHIVED -> "Archived"
}
internal fun SongStatus.label(): String? = when (this) { SongStatus.ONGOING -> null; SongStatus.FINISHED -> "Finished"; SongStatus.ARCHIVED -> "Archived" }
internal fun SongStatus.chipLabel(): String = when (this) { SongStatus.ONGOING -> "Ongoing"; SongStatus.FINISHED -> "Finished"; SongStatus.ARCHIVED -> "Archived" }
internal fun SongStatus.chipTone(): TagTone = when (this) { SongStatus.ONGOING -> TagTone.Accent2; SongStatus.FINISHED -> TagTone.Accent; SongStatus.ARCHIVED -> TagTone.Neutral }
internal fun TakeType.label() = when (this) { TakeType.VOICE -> "Voice"; TakeType.PIANO -> "Piano"; TakeType.VOICE_PIANO -> "Voice + Piano" }
internal fun TakeType.shortBadge() = when (this) { TakeType.VOICE -> "VOX"; TakeType.PIANO -> "PNO"; TakeType.VOICE_PIANO -> "V+P" }
internal fun TakeType.icon() = when (this) { TakeType.VOICE -> SongPadIcons.Mic; TakeType.PIANO -> SongPadIcons.Piano; TakeType.VOICE_PIANO -> SongPadIcons.Waveform }
internal fun Take.statusBadge(): String? = when (status) {
    TakeStatus.TRANSCODING -> "Processing"; TakeStatus.FAILED -> "Failed"; TakeStatus.ORPHANED -> "Recovered"; else -> null
}
internal fun Long.dateLabel(): String = DateFormat.getDateInstance(DateFormat.MEDIUM).format(Date(this))
internal fun Long.relativeTimeLabel(): String {
    val diffMs = (System.currentTimeMillis() - this).coerceAtLeast(0L)
    val mins = diffMs / 60_000L
    val hours = mins / 60L
    val days = hours / 24L
    return when {
        mins < 1 -> "just now"
        mins < 60 -> "${mins}m ago"
        hours < 24 -> "${hours}h ago"
        days == 1L -> "Yesterday"
        days < 7 -> "${days}d ago"
        else -> DateFormat.getDateInstance(DateFormat.MEDIUM).format(Date(this))
    }
}
