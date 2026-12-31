package com.songpad.feature.song.detail

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.Spring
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
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.ClickableText
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.outlined.DriveFileMove
import androidx.compose.material.icons.filled.AddPhotoAlternate
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.outlined.Archive
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Checklist
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.FileOpen
import androidx.compose.material.icons.outlined.ImportExport
import androidx.compose.material.icons.outlined.Label
import androidx.compose.material.icons.outlined.NotificationsActive
import androidx.compose.material.icons.outlined.NotificationsOff
import androidx.compose.material.icons.outlined.Pause
import androidx.compose.material.icons.outlined.PlayArrow
import androidx.compose.material.icons.outlined.Replay
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material.icons.outlined.Star
import androidx.compose.material.icons.outlined.StarOutline
import androidx.compose.material.icons.outlined.Unarchive
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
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
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupProperties
import androidx.core.content.ContextCompat
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.songpad.core.model.lyrics.LyricsDocument
import com.songpad.core.model.lyrics.Section
import com.songpad.core.model.lyrics.SectionTag
import com.songpad.core.model.note.Note
import com.songpad.core.model.note.NoteValidation
import com.songpad.core.model.nudge.ReminderPreset
import com.songpad.core.model.song.SongActivity
import com.songpad.core.model.song.SongStatus
import com.songpad.core.model.take.Take
import com.songpad.core.model.take.TakeType
import com.songpad.core.model.usecase.DurationFormat
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import com.songpad.core.ui.components.AutoScrollingLyricField
import com.songpad.core.ui.components.ConfirmDialog
import com.songpad.core.ui.components.EmptyState
import com.songpad.core.ui.components.FilterPill
import com.songpad.core.ui.components.IconAction
import com.songpad.core.ui.components.ImportBottomSheet
import com.songpad.core.ui.components.RecordButton
import com.songpad.core.ui.components.RibbonPlayer
import com.songpad.core.ui.components.SecondaryButton
import com.songpad.core.ui.components.SheetOptionGroup
import com.songpad.core.ui.components.SheetOptionRow
import com.songpad.core.ui.components.SongPadBottomSheet
import com.songpad.core.ui.components.SongPadTopBar
import com.songpad.core.ui.components.TagChip
import com.songpad.core.ui.components.TagTone
import com.songpad.core.ui.components.TakeListItem
import com.songpad.core.ui.components.TextInputDialog
import com.songpad.core.ui.icons.SongPadIcons
import com.songpad.core.ui.theme.Dimens
import com.songpad.core.ui.theme.Radii
import com.songpad.core.ui.theme.SongPadFonts
import com.songpad.core.ui.theme.SongPadTheme
import com.songpad.core.ui.theme.Spacing
import com.songpad.core.ui.theme.rememberIsCompactLandscape
import com.songpad.core.ui.theme.rememberIsImeVisible
import com.songpad.feature.song.library.icon
import com.songpad.feature.song.library.label
import com.songpad.feature.song.library.relativeTimeLabel
import com.songpad.feature.song.library.resolveDisplayName
import com.songpad.feature.song.library.shortBadge
import com.songpad.feature.song.library.statusBadge
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Phase 0 §15 Song Home with Lyrics / Takes / Notes tabs, redesigned to match Capture.html. */
@Composable
fun SongDetailScreen(
    songId: String,
    initialTab: SongDetailTab,
    onBack: () -> Unit,
    onRecord: (String) -> Unit,
    onExport: (String) -> Unit,
    onSearchInSong: (String) -> Unit,
    onExportTake: (songId: String, takeId: String) -> Unit = { sId, _ -> onExport(sId) },
    onRequestImport: ((songId: String) -> Unit)? = null,
    onLaunchPiano: (String) -> Unit = {},
    onLaunchLyrics: (String) -> Unit = {},
    targetId: String? = null,
    viewModel: SongDetailViewModel = hiltViewModel(),
) {
    LaunchedEffect(songId) { viewModel.bind(songId, initialTab) }
    val context = LocalContext.current
    val importPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            val name = context.resolveDisplayName(uri) ?: "imported_file"
            val mime = context.contentResolver.getType(uri)
            viewModel.importIntoSong(name, mime) { context.contentResolver.openInputStream(uri) }
        }
    }
    val lifecycleOwner = LocalLifecycleOwner.current
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_PAUSE || event == Lifecycle.Event.ON_STOP) {
                viewModel.flushPendingLyricsEdits()
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
            viewModel.flushPendingLyricsEdits()
        }
    }
    val state by viewModel.state.collectAsStateWithLifecycle()
    val dialog by viewModel.dialog.collectAsStateWithLifecycle()
    val isTakeSelectionMode = (state as? SongDetailState.Loaded)?.isTakeSelectionMode == true
    val recordingVoiceNote by viewModel.recordingVoiceNote.collectAsStateWithLifecycle()
    BackHandler(enabled = recordingVoiceNote) { viewModel.stopVoiceNote() }
    BackHandler(enabled = !recordingVoiceNote && isTakeSelectionMode) { viewModel.exitTakeSelectionMode() }
    val guardedBack = {
        viewModel.flushPendingLyricsEdits()
        when {
            recordingVoiceNote -> viewModel.stopVoiceNote()
            isTakeSelectionMode -> viewModel.exitTakeSelectionMode()
            else -> onBack()
        }
    }
    LaunchedEffect(Unit) { viewModel.navigateToLibrary.collect { onBack() } }
    val c = SongPadTheme.colors
    var scrollTarget by remember(songId) { mutableStateOf(targetId) }
    fun navigateToRef(tab: SongDetailTab, id: String) { viewModel.selectTab(tab); scrollTarget = id }

    when (val s = state) {
        SongDetailState.Loading -> Column(Modifier.fillMaxSize()) { SongPadTopBar(title = null, onBack = onBack) }
        SongDetailState.NotFound -> Column(Modifier.fillMaxSize()) {
            SongPadTopBar(title = null, onBack = onBack)
            EmptyState(SongPadIcons.MusicNote, "This song is gone", "It may have been deleted.", actionLabel = "Back to library", onAction = onBack)
        }
        is SongDetailState.Loaded -> {
            val isImeVisible = rememberIsImeVisible()
            val isCompactLandscape = rememberIsCompactLandscape()
            val compactHeaderForKeyboard = isImeVisible && (s.tab == SongDetailTab.LYRICS || s.tab == SongDetailTab.NOTES)
            val pagerState = rememberPagerState(
                initialPage = s.tab.ordinal,
                pageCount = { SongDetailTab.entries.size },
            )
            val coroutineScope = rememberCoroutineScope()

            LaunchedEffect(s.tab) {
                if (pagerState.currentPage != s.tab.ordinal && !pagerState.isScrollInProgress) {
                    pagerState.animateScrollToPage(s.tab.ordinal)
                }
            }
            LaunchedEffect(pagerState.settledPage) {
                val settledTab = SongDetailTab.entries[pagerState.settledPage]
                if (settledTab != s.tab) {
                    viewModel.selectTab(settledTab)
                }
            }

            Box(Modifier.fillMaxSize()) {
                Column(Modifier.fillMaxSize()) {
                    if (isCompactLandscape && compactHeaderForKeyboard) {
                        // Collapse header & tab bar completely in landscape while typing so the text being typed stays fully visible above IME
                        Spacer(Modifier.height(2.dp))
                    } else if (isCompactLandscape) {
                        // Merged single-row landscape Song Detail top bar: [<] [Title] [Tabs] [⋮]
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 12.dp, vertical = 4.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            IconAction(
                                icon = Icons.AutoMirrored.Filled.KeyboardArrowLeft,
                                contentDescription = "Back",
                                onClick = { guardedBack() },
                                outlined = true,
                            )
                            Text(
                                text = s.song.name,
                                style = MaterialTheme.typography.titleMedium.copy(
                                    fontFamily = SongPadFonts.heading,
                                    fontSize = 17.sp,
                                    lineHeight = 20.sp,
                                ),
                                color = c.text,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier
                                    .widthIn(min = 80.dp, max = 180.dp)
                                    .clip(RoundedCornerShape(Radii.sm))
                                    .clickable { viewModel.showDialog(SongDetailDialog.RenameSong) }
                                    .padding(vertical = 2.dp),
                            )
                            SongDetailUnderlineTabs(
                                tabs = SongDetailTab.entries,
                                selectedTab = SongDetailTab.entries[pagerState.currentPage],
                                pageOffsetFraction = pagerState.currentPageOffsetFraction,
                                currentPage = pagerState.currentPage,
                                onSelectTab = { tab ->
                                    viewModel.selectTab(tab)
                                    coroutineScope.launch {
                                        pagerState.animateScrollToPage(tab.ordinal)
                                    }
                                },
                                compact = true,
                                modifier = Modifier.weight(1f),
                            )
                            IconAction(
                                icon = Icons.Filled.MoreVert,
                                contentDescription = "Song options",
                                onClick = { viewModel.showDialog(SongDetailDialog.SongOptions) },
                                outlined = true,
                            )
                        }
                    } else {
                        if (!compactHeaderForKeyboard) {
                            // Clean top header: [< Back] [Song Name] ... [⋮ Options]
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(start = 16.dp, end = 16.dp, top = 10.dp, bottom = 6.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp),
                            ) {
                                IconAction(
                                    icon = Icons.AutoMirrored.Filled.KeyboardArrowLeft,
                                    contentDescription = "Back",
                                    onClick = { guardedBack() },
                                    outlined = true,
                                )
                                Text(
                                    text = s.song.name,
                                    style = MaterialTheme.typography.headlineSmall.copy(
                                        fontFamily = SongPadFonts.heading,
                                        fontSize = 21.sp,
                                        lineHeight = 25.sp,
                                    ),
                                    color = c.text,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier
                                        .weight(1f)
                                        .clip(RoundedCornerShape(Radii.sm))
                                        .clickable { viewModel.showDialog(SongDetailDialog.RenameSong) }
                                        .padding(vertical = 4.dp),
                                )
                                IconAction(
                                    icon = Icons.Filled.MoreVert,
                                    contentDescription = "Song options",
                                    onClick = { viewModel.showDialog(SongDetailDialog.SongOptions) },
                                    outlined = true,
                                )
                            }
                        } else {
                            Spacer(Modifier.height(6.dp))
                        }

                        // VLC-inspired underline tabs synced with HorizontalPager
                        SongDetailUnderlineTabs(
                            tabs = SongDetailTab.entries,
                            selectedTab = SongDetailTab.entries[pagerState.currentPage],
                            pageOffsetFraction = pagerState.currentPageOffsetFraction,
                            currentPage = pagerState.currentPage,
                            onSelectTab = { tab ->
                                viewModel.selectTab(tab)
                                coroutineScope.launch {
                                    pagerState.animateScrollToPage(tab.ordinal)
                                }
                            },
                            modifier = Modifier.padding(bottom = if (compactHeaderForKeyboard) 4.dp else 8.dp),
                        )
                    }

                    var lastNowPlaying by remember { mutableStateOf<NowPlaying?>(null) }
                    if (s.nowPlaying != null) {
                        lastNowPlaying = s.nowPlaying
                    }
                    LaunchedEffect(s.nowPlaying?.take?.id) {
                        val np = s.nowPlaying ?: return@LaunchedEffect
                        viewModel.ensureTakePlaybackAssetsLoaded(np.take)
                    }
                    DisposableEffect(s.nowPlaying?.take?.id) {
                        onDispose { viewModel.stopPianoAudition() }
                    }

                    val showSelectionBar = s.isTakeSelectionMode && s.tab == SongDetailTab.TAKES
                    val showPlaybackOverlay = s.nowPlaying != null && !showSelectionBar
                    val showQuickRecordFab = s.tab != SongDetailTab.NOTES && !isImeVisible && !showSelectionBar
                    val showLandscapeRail = isCompactLandscape && s.tab != SongDetailTab.NOTES && !isImeVisible && !s.isTakeSelectionMode
                    val triggerImport: () -> Unit = {
                        if (onRequestImport != null) {
                            onRequestImport(s.song.id)
                        } else {
                            viewModel.openImportDialog()
                        }
                    }

                    Row(Modifier.weight(1f).fillMaxWidth()) {
                    Box(Modifier.weight(1f).fillMaxHeight()) {
                        HorizontalPager(
                            state = pagerState,
                            userScrollEnabled = !s.isTakeSelectionMode,
                            modifier = Modifier.fillMaxSize(),
                        ) { page ->
                            when (SongDetailTab.entries[page]) {
                                SongDetailTab.HOME -> HomeTab(
                                    s = s,
                                    vm = viewModel,
                                    onSelectTab = { tab ->
                                        viewModel.selectTab(tab)
                                        coroutineScope.launch {
                                            pagerState.animateScrollToPage(tab.ordinal)
                                        }
                                    },
                                )
                                SongDetailTab.LYRICS -> LyricsTab(
                                    state = s.lyrics,
                                    vm = viewModel,
                                    scrollTarget = scrollTarget,
                                    onScrolled = { scrollTarget = null },
                                )
                                SongDetailTab.TAKES -> TakesTab(
                                    state = s.takes,
                                    vm = viewModel,
                                    onRecord = { onRecord(s.song.id) },
                                    scrollTarget = scrollTarget,
                                    onScrolled = { scrollTarget = null },
                                    selectionMode = s.isTakeSelectionMode,
                                    selectedTakeIds = s.selectedTakeIds,
                                )
                                SongDetailTab.NOTES -> NotesTab(
                                    state = s.notes,
                                    vm = viewModel,
                                    sections = s.lyrics.documentOrNull()?.sections.orEmpty(),
                                    takes = s.takes.takesOrEmpty(),
                                    nowPlaying = s.nowPlaying,
                                    scrollTarget = scrollTarget,
                                    onScrolled = { scrollTarget = null },
                                    onNavigateToRef = ::navigateToRef,
                                )
                            }
                        }

                        // Floating playback bar + quick-record FAB overlaid with the same soft vertical
                        // gradient backdrop as LibraryScreen so scrolled content glides visibly underneath.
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
                                if (!isCompactLandscape) {
                                    Box(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .padding(end = 18.dp, bottom = 2.dp),
                                        contentAlignment = Alignment.CenterEnd,
                                    ) {
                                        androidx.compose.animation.AnimatedVisibility(
                                            visible = showPlaybackOverlay && showQuickRecordFab,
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
                                                onClick = { onRecord(s.song.id) },
                                                size = Dimens.recordFabDetail,
                                                haloWidth = 4.dp,
                                                modifier = Modifier.testTag("song_detail_playback_record_fab"),
                                            )
                                        }
                                    }
                                }

                                val np = s.nowPlaying ?: lastNowPlaying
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
                                            onSaveToNotes = { viewModel.savePianoNotesToSongNotes(np.take, np.pianoTimeline) },
                                            saveToNotesFeedback = "Saved ✓",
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
                    if (showLandscapeRail) {
                        SongDetailCaptureActionRail(
                            onLaunchLyrics = { onLaunchLyrics(s.song.id) },
                            onLaunchPiano = { onLaunchPiano(s.song.id) },
                            onImport = triggerImport,
                            onExport = { onExport(s.song.id) },
                            onRecord = { onRecord(s.song.id) },
                        )
                    }
                    }

                    AnimatedVisibility(
                        visible = showSelectionBar,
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
                            selectedCount = s.selectedTakeIds.size,
                            onCancel = viewModel::exitTakeSelectionMode,
                            onDelete = viewModel::requestDeleteSelectedTakes,
                        )
                    }
                }

                // Portrait floating horizontal bottom bar on Song Detail (fades out during playback)
                val portraitBarVisible = !isCompactLandscape && s.tab != SongDetailTab.NOTES && s.nowPlaying == null && !isImeVisible && !s.isTakeSelectionMode
                androidx.compose.animation.AnimatedVisibility(
                    visible = portraitBarVisible,
                    enter = slideInVertically(
                        animationSpec = tween(260, easing = FastOutSlowInEasing),
                        initialOffsetY = { it },
                    ) + fadeIn(tween(220, easing = FastOutSlowInEasing)),
                    exit = slideOutVertically(
                        animationSpec = tween(220, easing = FastOutSlowInEasing),
                        targetOffsetY = { it },
                    ) + fadeOut(tween(180, easing = FastOutSlowInEasing)),
                    modifier = Modifier.align(Alignment.BottomCenter),
                ) {
                    SongDetailCaptureBottomBar(
                        onLaunchLyrics = { onLaunchLyrics(s.song.id) },
                        onLaunchPiano = { onLaunchPiano(s.song.id) },
                        onImport = {
                            if (onRequestImport != null) {
                                onRequestImport(s.song.id)
                            } else {
                                viewModel.openImportDialog()
                            }
                        },
                        onExport = { onExport(s.song.id) },
                        onRecord = { onRecord(s.song.id) },
                    )
                }
            }
        }
    }

    when (val d = dialog) {
        SongDetailDialog.None -> Unit
        SongDetailDialog.SongOptions -> (state as? SongDetailState.Loaded)?.let { s ->
            val isFinished = s.song.status == SongStatus.FINISHED
            val isArchived = s.song.status == SongStatus.ARCHIVED
            val activeReminderLabel = s.activeSongReminder?.preset?.label ?: if (s.activeSongReminder != null) "Set" else null
            val statusSubtitle = buildList {
                if (isFinished) add("Finished")
                if (isArchived) add("Archived")
                if (activeReminderLabel != null) add("Reminder: $activeReminderLabel")
            }.joinToString(" · ").ifBlank { null }

            SongPadBottomSheet(
                onDismiss = viewModel::closeDialog,
                title = s.song.name,
                subtitle = statusSubtitle,
            ) {
                SheetOptionGroup {
                    SheetOptionRow(
                        label = "Rename",
                        leadingIcon = Icons.Outlined.Edit,
                        grouped = true,
                        onClick = { viewModel.showDialog(SongDetailDialog.RenameSong) },
                    )
                    SheetOptionRow(
                        label = if (s.song.isFavorite) "Remove from favorites" else "Add to favorites",
                        leadingIcon = if (s.song.isFavorite) Icons.Outlined.Star else Icons.Outlined.StarOutline,
                        accent = s.song.isFavorite,
                        grouped = true,
                        showTopDivider = true,
                        onClick = { viewModel.toggleFavorite(); viewModel.closeDialog() },
                    )
                    SheetOptionRow(
                        label = if (isFinished) "Reopen as Ongoing" else "Mark as Finished",
                        leadingIcon = if (isFinished) Icons.Outlined.Replay else Icons.Outlined.CheckCircle,
                        grouped = true,
                        showTopDivider = true,
                        onClick = { viewModel.toggleFinished(); viewModel.closeDialog() },
                    )
                    SheetOptionRow(
                        label = if (isArchived) "Unarchive" else "Archive",
                        leadingIcon = if (isArchived) Icons.Outlined.Unarchive else Icons.Outlined.Archive,
                        grouped = true,
                        showTopDivider = true,
                        onClick = { viewModel.toggleArchived(); viewModel.closeDialog() },
                    )
                    SheetOptionRow(
                        label = "Set reminder",
                        leadingIcon = Icons.Outlined.NotificationsActive,
                        meta = activeReminderLabel,
                        grouped = true,
                        showTopDivider = true,
                        onClick = { viewModel.showDialog(SongDetailDialog.SetReminder(targetTake = null)) },
                    )
                }
                Spacer(Modifier.height(4.dp))
                SheetOptionGroup {
                    SheetOptionRow(
                        label = "Import into song",
                        leadingIcon = Icons.Outlined.FileOpen,
                        grouped = true,
                        onClick = {
                            if (onRequestImport != null) {
                                viewModel.closeDialog()
                                onRequestImport(s.song.id)
                            } else {
                                viewModel.openImportDialog()
                            }
                        },
                    )
                    SheetOptionRow(
                        label = "Export & share",
                        leadingIcon = Icons.Outlined.Share,
                        grouped = true,
                        showTopDivider = true,
                        onClick = { viewModel.closeDialog(); onExport(s.song.id) },
                    )
                }
                Spacer(Modifier.height(4.dp))
                SheetOptionRow(
                    label = "Delete song",
                    leadingIcon = Icons.Outlined.Delete,
                    destructive = true,
                    onClick = { viewModel.showDialog(SongDetailDialog.ConfirmDeleteSong) },
                )
            }
        }
        is SongDetailDialog.SetReminder -> (state as? SongDetailState.Loaded)?.let { s ->
            val active = if (d.targetTake != null) s.activeTakeReminders[d.targetTake.id] else s.activeSongReminder
            val targetTitle = d.targetTake?.name ?: s.song.name
            SongPadBottomSheet(
                onDismiss = viewModel::closeDialog,
                title = "Set reminder",
                subtitle = targetTitle,
            ) {
                SheetOptionGroup {
                    ReminderPreset.entries.forEachIndexed { index, preset ->
                        SheetOptionRow(
                            label = preset.label,
                            leadingIcon = Icons.Outlined.Schedule,
                            accent = active?.preset == preset,
                            grouped = true,
                            showTopDivider = index > 0,
                            onClick = { viewModel.setReminder(preset, d.targetTake) },
                        )
                    }
                }
                if (active != null) {
                    Spacer(Modifier.height(4.dp))
                    SheetOptionRow(
                        label = "Clear reminder",
                        leadingIcon = Icons.Outlined.NotificationsOff,
                        destructive = true,
                        onClick = { viewModel.clearReminder(d.targetTake) },
                    )
                }
            }
        }
        SongDetailDialog.RenameSong -> (state as? SongDetailState.Loaded)?.let { s ->
            TextInputDialog("Rename song", "Song name", s.song.name, "Rename", onConfirm = viewModel::renameSong, onDismiss = viewModel::closeDialog)
        }
        is SongDetailDialog.TakeOptions -> (state as? SongDetailState.Loaded)?.let { s ->
            val isPlaying = s.nowPlaying?.take?.id == d.take.id && s.nowPlaying.isPlaying
            val takeReminder = s.activeTakeReminders[d.take.id]
            val reminderLabel = takeReminder?.preset?.label ?: if (takeReminder != null) "Set" else null
            SongPadBottomSheet(
                onDismiss = viewModel::closeDialog,
                title = d.take.name,
                subtitle = "${d.take.type.label()} · ${DurationFormat.mmss(d.take.durationMs)} · ${d.take.meta.createdAt.relativeTimeLabel()}",
            ) {
                SheetOptionGroup {
                    SheetOptionRow(
                        label = if (isPlaying) "Pause" else "Play",
                        leadingIcon = if (isPlaying) Icons.Outlined.Pause else Icons.Outlined.PlayArrow,
                        accent = isPlaying,
                        grouped = true,
                        onClick = { viewModel.togglePlayPause(d.take); viewModel.closeDialog() },
                    )
                    SheetOptionRow(
                        label = "Rename",
                        leadingIcon = Icons.Outlined.Edit,
                        grouped = true,
                        showTopDivider = true,
                        onClick = { viewModel.showDialog(SongDetailDialog.RenameTake(d.take)) },
                    )
                    SheetOptionRow(
                        label = "Set reminder",
                        leadingIcon = Icons.Outlined.NotificationsActive,
                        meta = reminderLabel,
                        grouped = true,
                        showTopDivider = true,
                        onClick = { viewModel.showDialog(SongDetailDialog.SetReminder(targetTake = d.take)) },
                    )
                    SheetOptionRow(
                        label = "Duplicate",
                        leadingIcon = Icons.Outlined.ContentCopy,
                        grouped = true,
                        showTopDivider = true,
                        onClick = { viewModel.duplicateTake(d.take.id) },
                    )
                }
                Spacer(Modifier.height(4.dp))
                SheetOptionGroup {
                    SheetOptionRow(
                        label = "Export take",
                        leadingIcon = Icons.Outlined.Share,
                        grouped = true,
                        onClick = { viewModel.closeDialog(); onExportTake(s.song.id, d.take.id) },
                    )
                    SheetOptionRow(
                        label = "Move to another song…",
                        leadingIcon = Icons.AutoMirrored.Outlined.DriveFileMove,
                        grouped = true,
                        showTopDivider = true,
                        onClick = { viewModel.openMoveTakeDialog(d.take) },
                    )
                    SheetOptionRow(
                        label = "Select multiple…",
                        leadingIcon = Icons.Outlined.Checklist,
                        grouped = true,
                        showTopDivider = true,
                        onClick = { viewModel.enterTakeSelectionMode(d.take.id) },
                        modifier = Modifier.testTag("take_options_select_multiple"),
                    )
                }
                Spacer(Modifier.height(4.dp))
                SheetOptionRow(
                    label = "Delete take",
                    leadingIcon = Icons.Outlined.Delete,
                    destructive = true,
                    onClick = { viewModel.showDialog(SongDetailDialog.ConfirmDeleteTake(d.take)) },
                )
            }
        }
        is SongDetailDialog.RenameTake -> TextInputDialog("Rename take", "Take name", d.take.name, "Rename", onConfirm = { viewModel.renameTake(d.take.id, it) }, onDismiss = viewModel::closeDialog)
        is SongDetailDialog.MoveTake -> SongPadBottomSheet(
            onDismiss = viewModel::closeDialog,
            title = "Move \"${d.take.name}\" to…",
        ) {
            if (d.songs.isNotEmpty()) {
                SheetOptionGroup {
                    d.songs.forEachIndexed { index, song ->
                        SheetOptionRow(
                            label = song.name,
                            leadingIcon = SongPadIcons.MusicNote,
                            meta = "${song.takeCount} take${if (song.takeCount == 1) "" else "s"}",
                            grouped = true,
                            showTopDivider = index > 0,
                            onClick = { viewModel.moveTake(d.take.id, song.id) },
                        )
                    }
                }
            } else {
                Text("No other songs available.", Modifier.padding(Spacing.lg), color = c.textSecondary)
            }
        }
        is SongDetailDialog.SectionOptions -> SongPadBottomSheet(
            onDismiss = viewModel::closeDialog,
            title = d.section.displayLabel,
            subtitle = d.section.bodyText.lineSequence().firstOrNull()?.takeIf { it.isNotBlank() } ?: "Empty lyric section",
        ) {
            SheetOptionGroup {
                SheetOptionRow(
                    label = "Edit in Lyrics",
                    leadingIcon = Icons.Outlined.Edit,
                    grouped = true,
                    onClick = {
                        viewModel.closeDialog()
                        navigateToRef(SongDetailTab.LYRICS, d.section.id)
                    },
                )
                SheetOptionRow(
                    label = "Change section tag…",
                    leadingIcon = Icons.Outlined.Label,
                    grouped = true,
                    showTopDivider = true,
                    onClick = { viewModel.showDialog(SongDetailDialog.RetagSection(d.section)) },
                )
            }
            Spacer(Modifier.height(4.dp))
            SheetOptionRow(
                label = "Delete section",
                leadingIcon = Icons.Outlined.Delete,
                destructive = true,
                onClick = { viewModel.showDialog(SongDetailDialog.ConfirmDeleteSection(d.section.id, d.section.displayLabel)) },
            )
        }
        is SongDetailDialog.RetagSection -> SectionTagBottomSheet(
            title = "Section tag",
            activeTag = d.section.tag,
            onSelectTag = { tag, custom -> viewModel.retagSection(d.section.id, tag, custom) },
            onDismiss = viewModel::closeDialog,
        )
        is SongDetailDialog.NoteOptions -> (state as? SongDetailState.Loaded)?.let { s ->
            val voiceTake = d.note.voiceTakeId?.let { vid -> s.takes.takesOrEmpty().firstOrNull { it.id == vid } }
            val isPlayingVoice = voiceTake != null && s.nowPlaying?.take?.id == voiceTake.id && s.nowPlaying.isPlaying
            val noteTitle = d.note.bodyText.ifBlank { if (d.note.voiceTakeId != null) "Voice note" else "Photo note" }
            SongPadBottomSheet(
                onDismiss = viewModel::closeDialog,
                title = noteTitle,
                subtitle = "Note · ${d.note.meta.updatedAt.relativeTimeLabel()}",
            ) {
                SheetOptionGroup {
                    var hasRow = false
                    if (voiceTake != null) {
                        SheetOptionRow(
                            label = if (isPlayingVoice) "Pause voice note" else "Play voice note",
                            leadingIcon = if (isPlayingVoice) Icons.Outlined.Pause else Icons.Outlined.PlayArrow,
                            accent = isPlayingVoice,
                            grouped = true,
                            onClick = { viewModel.togglePlayPause(voiceTake); viewModel.closeDialog() },
                        )
                        hasRow = true
                    }
                    SheetOptionRow(
                        label = "View in Notes",
                        leadingIcon = Icons.Outlined.Visibility,
                        grouped = true,
                        showTopDivider = hasRow,
                        onClick = {
                            viewModel.closeDialog()
                            navigateToRef(SongDetailTab.NOTES, d.note.id)
                        },
                    )
                    if (d.note.voiceTakeId == null) {
                        SheetOptionRow(
                            label = "Edit note",
                            leadingIcon = Icons.Outlined.Edit,
                            grouped = true,
                            showTopDivider = true,
                            onClick = {
                                viewModel.closeDialog()
                                viewModel.selectTab(SongDetailTab.NOTES)
                                viewModel.composeNote(d.note.bodyText, d.note.id)
                            },
                        )
                    }
                }
                Spacer(Modifier.height(4.dp))
                SheetOptionRow(
                    label = "Delete note",
                    leadingIcon = Icons.Outlined.Delete,
                    destructive = true,
                    onClick = { viewModel.showDialog(SongDetailDialog.ConfirmDeleteNote(d.note.id)) },
                )
            }
        }
        is SongDetailDialog.ConfirmDeleteTake -> ConfirmDialog("Delete \"${d.take.name}\"?", "The take is removed from this song. Its file is purged after 7 days.", "Delete", onConfirm = { viewModel.deleteTake(d.take.id) }, onDismiss = viewModel::closeDialog)
        is SongDetailDialog.ConfirmDeleteTakes -> {
            val count = d.takes.size
            ConfirmDialog(
                title = "Delete $count take${if (count == 1) "" else "s"}?",
                body = "Selected takes are removed from this song. Their files are purged after 7 days.",
                confirmLabel = "Delete $count",
                onConfirm = viewModel::confirmDeleteSelectedTakes,
                onDismiss = viewModel::closeDialog,
            )
        }
        is SongDetailDialog.ConfirmDeleteSection -> ConfirmDialog("Delete ${d.label}?", "Its lyrics are removed. This can't be undone.", "Delete", onConfirm = { viewModel.deleteSection(d.sectionId) }, onDismiss = viewModel::closeDialog)
        is SongDetailDialog.ConfirmDeleteNote -> ConfirmDialog("Delete note?", "This can't be undone.", "Delete", onConfirm = { viewModel.deleteNote(d.noteId) }, onDismiss = viewModel::closeDialog)
        SongDetailDialog.ConfirmDeleteSong -> ConfirmDialog("Delete this song?", "Takes, lyrics and notes go with it. Files are purged after 7 days.", "Delete song", onConfirm = viewModel::deleteSong, onDismiss = viewModel::closeDialog)
        is SongDetailDialog.Import -> ImportBottomSheet(
            title = "Import into song",
            subtitle = "Add an audio recording (.mp3, .wav, .m4a, .flac) as a take, or append lyrics from a .txt file.",
            allowBundle = false,
            isBusy = d.isBusy,
            statusTitle = d.statusTitle,
            statusBody = d.statusBody,
            isError = d.isError,
            onPickBundleOrAny = { importPicker.launch(arrayOf("*/*")) },
            onPickAudio = { importPicker.launch(arrayOf("audio/*", "application/ogg", "application/flac", "*/*")) },
            onPickLyrics = { importPicker.launch(arrayOf("text/*", "*/*")) },
            onDismiss = viewModel::closeDialog,
        )
    }
}

@Composable
private fun SongDetailCaptureBottomBar(
    onLaunchLyrics: () -> Unit,
    onLaunchPiano: () -> Unit,
    onImport: () -> Unit,
    onExport: () -> Unit,
    onRecord: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = SongPadTheme.colors
    var showTransferMenu by remember { mutableStateOf(false) }
    Box(
        modifier = modifier
            .fillMaxWidth()
            .background(
                Brush.verticalGradient(
                    0.0f to Color.Transparent,
                    0.55f to c.bg.copy(alpha = 0.28f),
                    0.80f to c.bg.copy(alpha = 0.65f),
                    1.0f to c.bg.copy(alpha = 0.92f),
                ),
            ),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(start = 20.dp, end = 20.dp, top = 24.dp, bottom = 14.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            SongDetailDockCircle(
                icon = SongPadIcons.Lyrics,
                contentDescription = "Record with Lyrics",
                onClick = onLaunchLyrics,
                size = 52.dp,
                iconSize = 21.dp,
                modifier = Modifier.testTag("quick_lyrics_button"),
            )
            SongDetailDockCircle(
                icon = SongPadIcons.Piano,
                contentDescription = "Record with Piano",
                onClick = onLaunchPiano,
                size = 52.dp,
                iconSize = 21.dp,
                modifier = Modifier.testTag("quick_piano_button"),
            )
            Box {
                SongDetailDockCircle(
                    icon = Icons.Outlined.ImportExport,
                    contentDescription = "Import or export song",
                    onClick = { showTransferMenu = !showTransferMenu },
                    active = showTransferMenu,
                    size = 52.dp,
                    iconSize = 21.dp,
                    modifier = Modifier.testTag("song_detail_transfer_button"),
                )
                if (showTransferMenu) {
                    val density = LocalDensity.current
                    val yOffsetPx = with(density) { (-12).dp.roundToPx() }
                    Popup(
                        alignment = Alignment.TopCenter,
                        offset = IntOffset(0, yOffsetPx),
                        onDismissRequest = { showTransferMenu = false },
                        properties = PopupProperties(focusable = true),
                    ) {
                        SongDetailTransferPopover(
                            onImport = { showTransferMenu = false; onImport() },
                            onExport = { showTransferMenu = false; onExport() },
                        )
                    }
                }
            }

            Surface(
                onClick = onRecord,
                shape = RoundedCornerShape(Radii.pill),
                color = c.record,
                contentColor = c.onAccent,
                shadowElevation = 8.dp,
                modifier = Modifier
                    .height(52.dp)
                    .sizeIn(minWidth = Dimens.minTouchTarget, minHeight = Dimens.minTouchTarget)
                    .testTag("song_detail_record_button")
                    .semantics { contentDescription = "Record voice" },
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 20.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(
                        imageVector = SongPadIcons.Mic,
                        contentDescription = null,
                        modifier = Modifier.size(20.dp),
                    )
                    Text(
                        text = "Record",
                        style = MaterialTheme.typography.labelLarge.copy(
                            fontSize = 15.sp,
                            fontWeight = FontWeight.SemiBold,
                        ),
                        maxLines = 1,
                    )
                }
            }
        }
    }
}

@Composable
private fun SongDetailCaptureActionRail(
    onLaunchLyrics: () -> Unit,
    onLaunchPiano: () -> Unit,
    onImport: () -> Unit,
    onExport: () -> Unit,
    onRecord: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = SongPadTheme.colors
    var showTransferMenu by remember { mutableStateOf(false) }

    Box(
        modifier = modifier
            .fillMaxHeight()
            .navigationBarsPadding()
            .padding(start = 4.dp, end = 10.dp, top = 6.dp, bottom = 6.dp),
        contentAlignment = Alignment.Center,
    ) {
        Surface(
            shape = RoundedCornerShape(Radii.pill),
            color = c.glassFill,
            contentColor = c.text,
            border = BorderStroke(1.dp, c.glassStroke),
            shadowElevation = if (c.isDark) 4.dp else 8.dp,
        ) {
            Column(
                modifier = Modifier.padding(horizontal = 6.dp, vertical = 8.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                SongDetailRailPillButton(
                    icon = SongPadIcons.Lyrics,
                    contentDescription = "Record with Lyrics",
                    onClick = onLaunchLyrics,
                    modifier = Modifier.testTag("quick_lyrics_button"),
                )
                SongDetailRailPillButton(
                    icon = SongPadIcons.Piano,
                    contentDescription = "Record with Piano",
                    onClick = onLaunchPiano,
                    modifier = Modifier.testTag("quick_piano_button"),
                )
                Box {
                    SongDetailRailPillButton(
                        icon = Icons.Outlined.ImportExport,
                        contentDescription = "Import or export song",
                        active = showTransferMenu,
                        onClick = { showTransferMenu = !showTransferMenu },
                        modifier = Modifier.testTag("song_detail_transfer_button"),
                    )
                    if (showTransferMenu) {
                        val density = LocalDensity.current
                        val xOffsetPx = with(density) { (-206).dp.roundToPx() }
                        Popup(
                            alignment = Alignment.CenterStart,
                            offset = IntOffset(xOffsetPx, 0),
                            onDismissRequest = { showTransferMenu = false },
                            properties = PopupProperties(focusable = true),
                        ) {
                            SongDetailTransferPopover(
                                onImport = { showTransferMenu = false; onImport() },
                                onExport = { showTransferMenu = false; onExport() },
                            )
                        }
                    }
                }
                HorizontalDivider(
                    color = c.divider.copy(alpha = 0.55f),
                    thickness = 0.8.dp,
                    modifier = Modifier
                        .width(24.dp)
                        .padding(vertical = 2.dp),
                )
                Surface(
                    onClick = onRecord,
                    shape = CircleShape,
                    color = c.record,
                    contentColor = c.onAccent,
                    shadowElevation = 4.dp,
                    modifier = Modifier
                        .size(48.dp)
                        .testTag("song_detail_record_button")
                        .semantics { contentDescription = "Record voice" },
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Icon(
                            imageVector = SongPadIcons.Mic,
                            contentDescription = null,
                            modifier = Modifier.size(21.dp),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun SongDetailRailPillButton(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    contentDescription: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    active: Boolean = false,
) {
    val c = SongPadTheme.colors
    Surface(
        onClick = onClick,
        shape = CircleShape,
        color = if (active) c.accent100 else Color.Transparent,
        contentColor = if (active) c.accent800 else c.accent,
        modifier = modifier
            .size(42.dp)
            .semantics { this.contentDescription = contentDescription },
    ) {
        Box(contentAlignment = Alignment.Center) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                modifier = Modifier.size(20.dp),
            )
        }
    }
}

@Composable
private fun SongDetailTransferPopover(
    onImport: () -> Unit,
    onExport: () -> Unit,
) {
    val c = SongPadTheme.colors
    Surface(
        shape = RoundedCornerShape(20.dp),
        color = c.surface,
        contentColor = c.text,
        shadowElevation = if (c.isDark) 6.dp else 10.dp,
        modifier = Modifier.width(196.dp),
    ) {
        Column(modifier = Modifier.padding(vertical = 6.dp)) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(onClick = onImport)
                    .padding(horizontal = 16.dp, vertical = 13.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Icon(Icons.Outlined.FileOpen, contentDescription = null, tint = c.textSecondary, modifier = Modifier.size(19.dp))
                Text("Import into song", style = MaterialTheme.typography.bodyMedium.copy(fontSize = 14.sp, fontWeight = FontWeight.Medium), color = c.text)
            }
            HorizontalDivider(color = c.divider.copy(alpha = 0.5f), thickness = 0.5.dp, modifier = Modifier.padding(horizontal = 16.dp))
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(onClick = onExport)
                    .padding(horizontal = 16.dp, vertical = 13.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Icon(Icons.Outlined.Share, contentDescription = null, tint = c.textSecondary, modifier = Modifier.size(19.dp))
                Text("Export & share", style = MaterialTheme.typography.bodyMedium.copy(fontSize = 14.sp, fontWeight = FontWeight.Medium), color = c.text)
            }
        }
    }
}

@Composable
private fun SongDetailDockCircle(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    contentDescription: String,
    onClick: () -> Unit,
    size: androidx.compose.ui.unit.Dp,
    iconSize: androidx.compose.ui.unit.Dp,
    modifier: Modifier = Modifier,
    active: Boolean = false,
) {
    val c = SongPadTheme.colors
    Surface(
        onClick = onClick,
        shape = CircleShape,
        color = if (active) c.accent100 else c.surface,
        contentColor = if (active) c.accent800 else c.accent,
        shadowElevation = if (c.isDark) 3.dp else 7.dp,
        modifier = modifier
            .size(size)
            .sizeIn(minWidth = 42.dp, minHeight = 42.dp)
            .semantics { this.contentDescription = contentDescription },
    ) {
        Box(contentAlignment = Alignment.Center) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                modifier = Modifier.size(iconSize),
            )
        }
    }
}

/**
 * VLC-inspired underline tab strip: crisp uppercase labels across the full width with a sliding
 * accent indicator bar directly synchronized to the pager offset.
 */
@Composable
private fun SongDetailUnderlineTabs(
    tabs: List<SongDetailTab>,
    selectedTab: SongDetailTab,
    pageOffsetFraction: Float,
    currentPage: Int,
    onSelectTab: (SongDetailTab) -> Unit,
    modifier: Modifier = Modifier,
    compact: Boolean = false,
) {
    val c = SongPadTheme.colors
    Column(modifier = modifier.fillMaxWidth()) {
        BoxWithConstraints(modifier = Modifier.fillMaxWidth()) {
            val tabWidth = maxWidth / tabs.size
            val indicatorFraction = (currentPage + pageOffsetFraction).coerceIn(0f, (tabs.size - 1).toFloat())
            val indicatorWidth = tabWidth * 0.62f
            val indicatorStart = tabWidth * indicatorFraction + (tabWidth - indicatorWidth) / 2f

            Column(modifier = Modifier.fillMaxWidth()) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    tabs.forEach { tab ->
                        val isSelected = selectedTab == tab
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .clickable { onSelectTab(tab) }
                                .padding(vertical = if (compact) 8.dp else 12.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                text = tab.label.uppercase(),
                                style = MaterialTheme.typography.labelMedium.copy(
                                    fontSize = 12.5.sp,
                                    letterSpacing = 0.8.sp,
                                    fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Medium,
                                ),
                                color = if (isSelected) c.accent else c.textSecondary,
                                maxLines = 1,
                            )
                        }
                    }
                }
                Box(modifier = Modifier.fillMaxWidth().height(2.5.dp)) {
                    HorizontalDivider(
                        color = c.divider.copy(alpha = 0.45f),
                        thickness = 0.5.dp,
                        modifier = Modifier.align(Alignment.BottomCenter),
                    )
                    Box(
                        modifier = Modifier
                            .padding(start = indicatorStart)
                            .width(indicatorWidth)
                            .height(2.5.dp)
                            .clip(RoundedCornerShape(topStart = 2.dp, topEnd = 2.dp))
                            .background(c.accent)
                            .align(Alignment.BottomStart),
                    )
                }
            }
        }
    }
}

@Composable
private fun HomeTab(
    s: SongDetailState.Loaded,
    vm: SongDetailViewModel,
    onSelectTab: (SongDetailTab) -> Unit,
) {
    val c = SongPadTheme.colors
    val isCompactLandscape = rememberIsCompactLandscape()
    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(
            start = Spacing.screen,
            end = if (isCompactLandscape) 8.dp else Spacing.screen,
            top = 2.dp,
            bottom = if (isCompactLandscape) 80.dp else 112.dp,
        ),
        verticalArrangement = Arrangement.spacedBy(9.dp),
    ) {
        item {
            Text(
                text = "RECENT ACTIVITY",
                style = MaterialTheme.typography.labelSmall.copy(
                    fontWeight = FontWeight.Bold,
                    letterSpacing = 1.sp,
                    fontSize = 11.sp,
                ),
                color = c.textTertiary,
                modifier = Modifier.padding(horizontal = 2.dp, vertical = 4.dp),
            )
        }
        if (s.activity.isEmpty()) {
            item {
                Box(Modifier.fillMaxWidth().padding(vertical = 36.dp), contentAlignment = Alignment.Center) {
                    Text(
                        text = "Empty song — hit Record or add a lyric section.",
                        style = MaterialTheme.typography.bodyMedium,
                        color = c.textSecondary,
                    )
                }
            }
        } else {
            items(s.activity, key = { it.key() }) { a ->
                when (a) {
                    is SongActivity.TakeSaved -> ActivityFeedCard(
                        badgeText = a.take.type.shortBadge(),
                        badgeBg = c.accent100,
                        badgeFg = c.accent800,
                        title = "${a.take.name} · ${DurationFormat.mmss(a.take.durationMs)}",
                        subtitle = "${a.take.type.label()} · ${a.take.meta.createdAt.relativeTimeLabel()}",
                        onClick = { vm.togglePlayPause(a.take) },
                        onMoreClick = { vm.showDialog(SongDetailDialog.TakeOptions(a.take)) },
                    )
                    is SongActivity.SectionEdited -> ActivityFeedCard(
                        badgeText = "LYR",
                        badgeBg = c.accent2_100,
                        badgeFg = c.accent2_800,
                        title = a.section.displayLabel,
                        subtitle = a.section.bodyText.lineSequence().firstOrNull()?.takeIf { it.isNotBlank() } ?: "(empty)",
                        onClick = { onSelectTab(SongDetailTab.LYRICS) },
                        onMoreClick = { vm.showDialog(SongDetailDialog.SectionOptions(a.section)) },
                    )
                    is SongActivity.NoteAdded -> ActivityFeedCard(
                        badgeText = "NTE",
                        badgeBg = c.neutral100,
                        badgeFg = c.neutral800,
                        title = a.note.bodyText.ifBlank { if (a.note.voiceTakeId != null) "Voice note" else "Photo note" },
                        subtitle = "Note · ${a.note.meta.updatedAt.relativeTimeLabel()}",
                        onClick = { onSelectTab(SongDetailTab.NOTES) },
                        onMoreClick = { vm.showDialog(SongDetailDialog.NoteOptions(a.note)) },
                    )
                }
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ActivityFeedCard(
    badgeText: String,
    badgeBg: Color,
    badgeFg: Color,
    title: String,
    subtitle: String,
    onClick: () -> Unit,
    onMoreClick: (() -> Unit)? = null,
    onLongClick: (() -> Unit)? = onMoreClick,
) {
    val c = SongPadTheme.colors
    val shape = RoundedCornerShape(Radii.card)
    Surface(
        shape = shape,
        color = c.surface,
        border = BorderStroke(1.dp, c.divider),
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .combinedClickable(
                onClick = onClick,
                onLongClick = onLongClick,
            ),
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 15.dp, vertical = 13.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Box(
                modifier = Modifier
                    .size(32.dp)
                    .clip(CircleShape)
                    .background(badgeBg),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = badgeText,
                    style = MaterialTheme.typography.labelSmall.copy(
                        fontWeight = FontWeight.Bold,
                        fontSize = 10.sp,
                        letterSpacing = 0.4.sp,
                    ),
                    color = badgeFg,
                )
            }
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = title,
                    style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold, fontSize = 14.sp),
                    color = c.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Spacer(Modifier.height(2.dp))
                Text(
                    text = subtitle,
                    style = MaterialTheme.typography.bodySmall.copy(fontSize = 12.sp),
                    color = c.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            if (onMoreClick != null) {
                Surface(
                    onClick = onMoreClick,
                    shape = CircleShape,
                    color = Color.Transparent,
                    modifier = Modifier.size(32.dp),
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Icon(
                            imageVector = Icons.Filled.MoreVert,
                            contentDescription = "Options for $title",
                            tint = c.textSecondary,
                            modifier = Modifier.size(18.dp),
                        )
                    }
                }
            }
        }
    }
}

private fun SongActivity.key() = when (this) {
    is SongActivity.TakeSaved -> "t-" + take.id
    is SongActivity.NoteAdded -> "n-" + note.id
    is SongActivity.SectionEdited -> "s-" + section.id
}

@Composable
private fun TakeRow(
    take: Take,
    nowPlaying: NowPlaying?,
    vm: SongDetailViewModel,
    selectionMode: Boolean = false,
    selected: Boolean = false,
) {
    val c = SongPadTheme.colors
    TakeListItem(
        name = take.name,
        typeLabel = take.type.label(),
        typeIcon = take.type.icon(),
        durationLabel = DurationFormat.mmss(take.durationMs),
        metaLine = take.meta.createdAt.relativeTimeLabel(),
        statusBadge = take.statusBadge(),
        isPlaying = nowPlaying?.take?.id == take.id && nowPlaying.isPlaying,
        selectionMode = selectionMode,
        selected = selected,
        onClick = {
            if (selectionMode) vm.toggleTakeSelection(take.id) else vm.togglePlayPause(take)
        },
        onPlay = {
            if (selectionMode) vm.toggleTakeSelection(take.id) else vm.togglePlayPause(take)
        },
        onLongClick = if (selectionMode) null else ({ vm.showDialog(SongDetailDialog.TakeOptions(take)) }),
        modifier = Modifier.testTag("take_row_${take.id}"),
        trailing = {
            Surface(
                onClick = { vm.showDialog(SongDetailDialog.TakeOptions(take)) },
                shape = CircleShape,
                color = Color.Transparent,
                modifier = Modifier.size(32.dp),
            ) {
                Box(contentAlignment = Alignment.Center) {
                    Icon(
                        imageVector = Icons.Filled.MoreVert,
                        contentDescription = "Take options",
                        tint = c.textSecondary,
                        modifier = Modifier.size(18.dp),
                    )
                }
            }
        },
    )
}

@Composable
private fun TakesTab(
    state: TakeListState,
    vm: SongDetailViewModel,
    onRecord: () -> Unit,
    scrollTarget: String?,
    onScrolled: () -> Unit,
    selectionMode: Boolean = false,
    selectedTakeIds: Set<String> = emptySet(),
) {
    val c = SongPadTheme.colors
    val listState = rememberLazyListState()
    val visibleTakes = state.takesOrEmpty()
    val allSelected = visibleTakes.isNotEmpty() && visibleTakes.all { it.id in selectedTakeIds }
    Column(Modifier.fillMaxSize()) {
        if (selectionMode) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(start = Spacing.screen, end = Spacing.screen, bottom = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(
                    text = if (selectedTakeIds.isEmpty()) "Select takes" else "${selectedTakeIds.size} selected",
                    style = MaterialTheme.typography.titleSmall.copy(
                        fontFamily = SongPadFonts.heading,
                        fontSize = 16.sp,
                    ),
                    color = c.text,
                    modifier = Modifier.testTag("takes_selection_count"),
                )
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    FilterPill(
                        text = if (allSelected) "Deselect all" else "Select all",
                        selected = allSelected,
                        onClick = vm::selectAllVisibleTakes,
                        modifier = Modifier.testTag("takes_select_all_button"),
                    )
                    FilterPill(
                        text = "Cancel",
                        selected = false,
                        onClick = vm::exitTakeSelectionMode,
                        modifier = Modifier.testTag("takes_cancel_selection_button"),
                    )
                }
            }
        } else {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(start = Spacing.screen, end = Spacing.screen, bottom = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    TakeFilter.entries.forEach { f ->
                        FilterPill(text = f.label, selected = state.filter == f, onClick = { vm.setTakeFilter(f) })
                    }
                }
                if (visibleTakes.isNotEmpty()) {
                    FilterPill(
                        text = "Select",
                        selected = false,
                        onClick = { vm.enterTakeSelectionMode() },
                        modifier = Modifier.testTag("takes_select_mode_button"),
                    )
                }
            }
        }
        when (state) {
            is TakeListState.Empty -> EmptyState(
                icon = SongPadIcons.Mic,
                title = "No takes",
                body = if (state.filter == TakeFilter.ALL) "Record your first take for this song." else "No ${state.filter.label} takes yet.",
                actionLabel = "Record",
                onAction = onRecord,
            )
            is TakeListState.Populated -> TakeList(state.takes, null, vm, listState, scrollTarget, onScrolled, selectionMode, selectedTakeIds)
            is TakeListState.Playing -> TakeList(state.takes, state.playing, vm, listState, scrollTarget, onScrolled, selectionMode, selectedTakeIds)
            is TakeListState.Transcoding -> TakeList(state.takes, state.playing, vm, listState, scrollTarget, onScrolled, selectionMode, selectedTakeIds)
            is TakeListState.Unavailable -> Column {
                Text(state.reason, Modifier.padding(Spacing.screen), color = c.warning, style = MaterialTheme.typography.bodyMedium)
                TakeList(state.takes, null, vm, listState, scrollTarget, onScrolled, selectionMode, selectedTakeIds)
            }
        }
    }
}

@Composable
private fun TakeList(
    takes: List<Take>,
    np: NowPlaying?,
    vm: SongDetailViewModel,
    listState: LazyListState,
    scrollTarget: String?,
    onScrolled: () -> Unit,
    selectionMode: Boolean = false,
    selectedTakeIds: Set<String> = emptySet(),
) {
    LaunchedEffect(scrollTarget, takes) {
        if (scrollTarget == null) return@LaunchedEffect
        val index = takes.indexOfFirst { it.id == scrollTarget }
        if (index >= 0) { listState.animateScrollToItem(index); onScrolled() }
    }
    val isCompactLandscape = rememberIsCompactLandscape()
    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        state = listState,
        contentPadding = PaddingValues(
            start = Spacing.screen,
            end = if (isCompactLandscape && !selectionMode) 8.dp else Spacing.screen,
            bottom = if (selectionMode) 24.dp else if (isCompactLandscape) 80.dp else 112.dp,
        ),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        items(takes, key = { it.id }) {
            TakeRow(
                take = it,
                nowPlaying = np,
                vm = vm,
                selectionMode = selectionMode,
                selected = it.id in selectedTakeIds,
            )
        }
    }
}

@Composable
internal fun BatchTakeSelectionBottomBar(
    selectedCount: Int,
    onCancel: () -> Unit,
    onDelete: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = SongPadTheme.colors
    Surface(
        color = c.surface,
        contentColor = c.text,
        border = BorderStroke(1.dp, c.divider),
        shadowElevation = 6.dp,
        modifier = modifier.fillMaxWidth(),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = Spacing.screen, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            SecondaryButton(
                text = "Cancel",
                onClick = onCancel,
                modifier = Modifier.testTag("batch_cancel_selection_button"),
            )
            Surface(
                onClick = onDelete,
                enabled = selectedCount > 0,
                shape = RoundedCornerShape(Radii.pill),
                color = if (selectedCount > 0) c.destructive else c.surfaceVariant,
                contentColor = if (selectedCount > 0) Color.White else c.textTertiary,
                modifier = Modifier
                    .defaultMinSize(minHeight = Dimens.minTouchTarget)
                    .testTag("batch_delete_takes_button"),
            ) {
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier.padding(horizontal = 20.dp, vertical = 12.dp),
                ) {
                    Text(
                        text = if (selectedCount > 0) "Delete ($selectedCount)" else "Delete",
                        style = MaterialTheme.typography.labelLarge.copy(
                            fontFamily = SongPadFonts.heading,
                            fontWeight = FontWeight.Normal,
                            fontSize = 14.sp,
                        ),
                    )
                }
            }
        }
    }
}

private fun LyricsState.documentOrNull(): LyricsDocument? = when (this) {
    is LyricsState.Editing -> document
    is LyricsState.Autosaved -> document
    is LyricsState.SectionInserting -> document
    LyricsState.Empty -> null
}

@Composable
private fun LyricsTab(state: LyricsState, vm: SongDetailViewModel, scrollTarget: String?, onScrolled: () -> Unit) {
    val c = SongPadTheme.colors
    val doc = state.documentOrNull()
    val scrollState = rememberScrollState()
    val focusManager = LocalFocusManager.current
    val isImeVisible = rememberIsImeVisible()
    val isCompactLandscape = rememberIsCompactLandscape()

    var focusedSectionId by remember { mutableStateOf<String?>(null) }
    var lastReturnedSectionId by remember { mutableStateOf<String?>(null) }
    var imeWasVisible by remember { mutableStateOf(false) }
    var knownSectionIds by remember { mutableStateOf<Set<String>?>(null) }
    var autoFocusSectionId by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(isImeVisible) {
        if (imeWasVisible && !isImeVisible) {
            if (focusedSectionId != null) {
                lastReturnedSectionId = focusedSectionId
            }
            focusedSectionId = null
            focusManager.clearFocus()
        }
        imeWasVisible = isImeVisible
    }

    Column(Modifier.fillMaxSize()) {
        if (!(isCompactLandscape && isImeVisible && focusedSectionId != null)) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(start = Spacing.screen, end = Spacing.screen, bottom = if (isCompactLandscape) 6.dp else 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(
                    text = when {
                        state is LyricsState.Editing && state.dirtySectionId != null -> "Draft saved locally…"
                        focusedSectionId != null -> "All changes saved · tap Done or hide keyboard to return to list"
                        else -> "All changes saved"
                    },
                    style = MaterialTheme.typography.labelSmall.copy(fontSize = 11.sp),
                    color = if (focusedSectionId != null) c.accent else c.textTertiary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f).padding(end = 8.dp),
                )
                Surface(
                    onClick = {
                        focusManager.clearFocus()
                        focusedSectionId = null
                        vm.beginInsertSection(null)
                    },
                    shape = RoundedCornerShape(Radii.pill),
                    color = c.accent100,
                    contentColor = c.accent800,
                ) {
                    Text(
                        text = "+ Section",
                        style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.SemiBold, fontSize = 12.sp),
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
                    )
                }
            }
        }
        if (doc == null || doc.sections.isEmpty()) {
            EmptyState(
                icon = SongPadIcons.Lyrics,
                title = "No lyrics yet",
                body = "Add a section — Verse, Chorus, Bridge — and write inside it. Sections can stay empty.",
                actionLabel = "Add section",
                onAction = { vm.beginInsertSection(null) },
            )
        } else {
            val sorted = doc.sections.sortedBy { it.sortOrder }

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

            LaunchedEffect(scrollTarget, sorted) {
                if (scrollTarget == null) return@LaunchedEffect
                val index = sorted.indexOfFirst { it.id == scrollTarget }
                if (index >= 0) {
                    onScrolled()
                }
            }

            // When a section is focused, levitate it to the top of the list and lock outer scroll at 0.
            // When unfocused, return it to its canonical sortOrder slot (and scroll down if it's at the bottom).
            LaunchedEffect(focusedSectionId) {
                if (focusedSectionId != null) {
                    scrollState.scrollTo(0)
                } else {
                    val returnedId = lastReturnedSectionId
                    if (returnedId != null) {
                        lastReturnedSectionId = null
                        val canonicalIndex = sorted.indexOfFirst { it.id == returnedId }
                        if (canonicalIndex >= sorted.lastIndex && sorted.size > 1) {
                            scrollState.animateScrollTo(scrollState.maxValue)
                        }
                    }
                }
            }

            val displaySections = remember(sorted, focusedSectionId) {
                val active = sorted.firstOrNull { it.id == focusedSectionId }
                if (active != null) {
                    listOf(active) + sorted.filterNot { it.id == active.id }
                } else {
                    sorted
                }
            }

            val compactLandscapeTyping = isCompactLandscape && isImeVisible && focusedSectionId != null
            if (compactLandscapeTyping) {
                val active = sorted.firstOrNull { it.id == focusedSectionId } ?: sorted.first()
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth()
                        .padding(horizontal = Spacing.screen, vertical = 4.dp),
                ) {
                    key(active.id) {
                        SectionEditorCard(
                            section = active,
                            vm = vm,
                            isLevitated = true,
                            dimmed = false,
                            autoFocus = autoFocusSectionId == active.id,
                            onAutoFocused = { if (autoFocusSectionId == active.id) autoFocusSectionId = null },
                            onFocused = { focusedSectionId = active.id },
                            onDoneEditing = {
                                lastReturnedSectionId = active.id
                                focusedSectionId = null
                                focusManager.clearFocus()
                            },
                            canMoveUp = false,
                            canMoveDown = false,
                            onMoveUp = {},
                            onMoveDown = {},
                            fillAvailableHeight = true,
                        )
                    }
                }
            } else {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .verticalScroll(scrollState, enabled = focusedSectionId == null)
                    .padding(
                        start = Spacing.screen,
                        end = if (isCompactLandscape) 8.dp else Spacing.screen,
                        bottom = if (focusedSectionId != null) 12.dp else 96.dp,
                    ),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                displaySections.forEach { section ->
                    key(section.id) {
                        val canonicalIndex = sorted.indexOfFirst { it.id == section.id }.coerceAtLeast(0)
                        val isLevitated = focusedSectionId == section.id
                        val isDimmed = focusedSectionId != null && !isLevitated
                        SectionEditorCard(
                            section = section,
                            vm = vm,
                            isLevitated = isLevitated,
                            dimmed = isDimmed,
                            autoFocus = autoFocusSectionId == section.id,
                            onAutoFocused = { if (autoFocusSectionId == section.id) autoFocusSectionId = null },
                            onFocused = { focusedSectionId = section.id },
                            onDoneEditing = {
                                lastReturnedSectionId = section.id
                                focusedSectionId = null
                                focusManager.clearFocus()
                            },
                            canMoveUp = focusedSectionId == null && canonicalIndex > 0,
                            canMoveDown = focusedSectionId == null && canonicalIndex < sorted.lastIndex,
                            onMoveUp = { vm.moveSection(section.id, canonicalIndex - 1) },
                            onMoveDown = { vm.moveSection(section.id, canonicalIndex + 1) },
                        )
                    }
                }
            }
            }
        }
    }
    if (state is LyricsState.SectionInserting) {
        SectionTagBottomSheet(
            title = "Add section",
            activeTag = null,
            onSelectTag = { tag, custom -> vm.insertSection(tag, custom) },
            onDismiss = vm::cancelInsertSection,
        )
    }
}

@Composable
internal fun SectionTagBottomSheet(
    title: String,
    activeTag: SectionTag?,
    onSelectTag: (SectionTag, String?) -> Unit,
    onDismiss: () -> Unit,
) {
    SongPadBottomSheet(onDismiss = onDismiss, title = title) {
        SheetOptionGroup {
            SectionTag.entries.filter { it != SectionTag.CUSTOM }.forEachIndexed { index, tag ->
                SheetOptionRow(
                    label = tag.label,
                    leadingIcon = Icons.Outlined.Label,
                    meta = if (activeTag == tag) "Active" else null,
                    accent = activeTag == tag,
                    grouped = true,
                    showTopDivider = index > 0,
                    onClick = { onSelectTag(tag, null) },
                )
            }
        }
        var custom by remember { mutableStateOf("") }
        Row(
            modifier = Modifier.padding(top = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            OutlinedTextField(
                value = custom,
                onValueChange = { custom = it },
                modifier = Modifier.weight(1f),
                label = { Text("Custom label") },
                singleLine = true,
            )
            SecondaryButton(
                text = "Add",
                enabled = custom.isNotBlank(),
                onClick = { onSelectTag(SectionTag.CUSTOM, custom.trim()) },
            )
        }
    }
}

@Composable
private fun SectionEditorCard(
    section: Section,
    vm: SongDetailViewModel,
    isLevitated: Boolean,
    dimmed: Boolean,
    autoFocus: Boolean,
    onAutoFocused: () -> Unit,
    onFocused: () -> Unit,
    onDoneEditing: () -> Unit,
    canMoveUp: Boolean,
    canMoveDown: Boolean,
    onMoveUp: () -> Unit,
    onMoveDown: () -> Unit,
    fillAvailableHeight: Boolean = false,
) {
    val c = SongPadTheme.colors
    val isCompactLandscape = rememberIsCompactLandscape()
    val isImeVisible = rememberIsImeVisible()
    val compactTyping = isCompactLandscape && isImeVisible && isLevitated
    var text by remember(section.id) { mutableStateOf(section.bodyText) }
    LaunchedEffect(section.bodyText) {
        if (!isLevitated && text != section.bodyText) {
            text = section.bodyText
        }
    }
    val focusRequester = remember { FocusRequester() }
    LaunchedEffect(autoFocus) {
        if (autoFocus && !fillAvailableHeight) {
            runCatching { focusRequester.requestFocus() }
            onAutoFocused()
        }
    }
    Surface(
        shape = RoundedCornerShape(if (compactTyping) 14.dp else Radii.card),
        color = c.surface,
        border = BorderStroke(if (isLevitated) 1.5.dp else 1.dp, if (isLevitated) c.accent else c.divider),
        shadowElevation = if (isLevitated) 6.dp else 0.dp,
        modifier = Modifier
            .fillMaxWidth()
            .then(if (fillAvailableHeight) Modifier.fillMaxHeight() else Modifier)
            .alpha(if (dimmed) 0.45f else 1f),
    ) {
        Column(
            modifier = Modifier.padding(
                horizontal = if (compactTyping) 12.dp else 16.dp,
                vertical = if (compactTyping) 8.dp else 14.dp,
            ),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth().padding(bottom = if (compactTyping) 4.dp else 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    TagChip(
                        text = section.displayLabel,
                        tone = TagTone.Accent,
                        onClick = { vm.showDialog(SongDetailDialog.RetagSection(section)) },
                    )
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
                            onClick = onDoneEditing,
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
                    if (canMoveUp) {
                        Surface(
                            onClick = onMoveUp,
                            shape = CircleShape,
                            color = Color.Transparent,
                            modifier = Modifier.size(28.dp),
                        ) {
                            Box(contentAlignment = Alignment.Center) {
                                Icon(Icons.Filled.KeyboardArrowUp, "Move up", tint = c.textTertiary, modifier = Modifier.size(18.dp))
                            }
                        }
                    }
                    if (canMoveDown) {
                        Surface(
                            onClick = onMoveDown,
                            shape = CircleShape,
                            color = Color.Transparent,
                            modifier = Modifier.size(28.dp),
                        ) {
                            Box(contentAlignment = Alignment.Center) {
                                Icon(Icons.Filled.KeyboardArrowDown, "Move down", tint = c.textTertiary, modifier = Modifier.size(18.dp))
                            }
                        }
                    }
                    Surface(
                        onClick = { vm.showDialog(SongDetailDialog.ConfirmDeleteSection(section.id, section.displayLabel)) },
                        shape = CircleShape,
                        color = Color.Transparent,
                        modifier = Modifier.size(28.dp),
                    ) {
                        Box(contentAlignment = Alignment.Center) {
                            Icon(Icons.Filled.Close, "Delete section", tint = c.textTertiary, modifier = Modifier.size(15.dp))
                        }
                    }
                }
            }
            if (fillAvailableHeight) {
                AutoScrollingLyricField(
                    value = text,
                    onValueChange = { text = it; vm.editSection(section.id, it) },
                    placeholder = "Type what you hear…",
                    textStyle = MaterialTheme.typography.bodyLarge.copy(
                        color = c.text,
                        fontSize = 15.sp,
                        lineHeight = 21.sp,
                    ),
                    placeholderColor = c.textTertiary,
                    cursorColor = c.accent,
                    autoFocus = autoFocus,
                    onAutoFocused = onAutoFocused,
                    onFocusChanged = { focused -> if (focused) onFocused() },
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth(),
                )
            } else {
                BasicTextField(
                    value = text,
                    onValueChange = { text = it; vm.editSection(section.id, it) },
                    textStyle = MaterialTheme.typography.bodyLarge.copy(
                        color = c.text,
                        fontSize = 15.sp,
                        lineHeight = 23.sp,
                    ),
                    cursorBrush = SolidColor(c.accent),
                    keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
                    minLines = if (isLevitated) 4 else 2,
                    maxLines = if (isLevitated) 7 else Int.MAX_VALUE,
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 52.dp)
                        .focusRequester(focusRequester)
                        .onFocusChanged { focusState ->
                            if (focusState.isFocused) {
                                onFocused()
                            }
                        },
                    decorationBox = { innerTextField ->
                        Box(Modifier.fillMaxWidth()) {
                            if (text.isEmpty()) {
                                Text(
                                    text = "Type what you hear…",
                                    style = MaterialTheme.typography.bodyLarge.copy(fontSize = 15.sp, lineHeight = 23.sp),
                                    color = c.textTertiary,
                                )
                            }
                            innerTextField()
                        }
                    },
                )
            }
        }
    }
}

private val MentionTriggerRegex = Regex("""@([\w\s]*)$""")

@Composable
private fun NotesTab(
    state: NotesState,
    vm: SongDetailViewModel,
    sections: List<Section>,
    takes: List<Take>,
    nowPlaying: NowPlaying?,
    scrollTarget: String?,
    onScrolled: () -> Unit,
    onNavigateToRef: (SongDetailTab, String) -> Unit,
) {
    val c = SongPadTheme.colors
    val listState = rememberLazyListState()
    val context = LocalContext.current
    val micLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) {
            if (state !is NotesState.Composing) vm.composeNote("")
            vm.beginVoiceNote()
        }
    }
    val photoLauncher = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        uri?.let {
            if (state !is NotesState.Composing) vm.composeNote("")
            vm.attachMedia(it.toString())
        }
    }

    val draft = when (state) {
        is NotesState.Composing -> state.draftText
        is NotesState.InvalidEmpty -> state.draftText
        is NotesState.MediaAttached -> state.draftText
        is NotesState.VoiceRecording -> state.draftText
        else -> ""
    }
    val editingNoteId = (state as? NotesState.Composing)?.editingNoteId
    val canAttach = editingNoteId == null
    val mentionMatch = remember(draft) { MentionTriggerRegex.find(draft) }
    val mentionQuery = mentionMatch?.groupValues?.getOrNull(1)?.trim().orEmpty()

    val isImeVisible = WindowInsets.ime.getBottom(LocalDensity.current) > 0
    LaunchedEffect(isImeVisible, state.notes.size) {
        if (state.notes.isNotEmpty() && isImeVisible && scrollTarget == null) {
            listState.animateScrollToItem(state.notes.lastIndex)
        }
    }

    Column(Modifier.fillMaxSize()) {
        // Chat-bubble message stream
        Box(Modifier.weight(1f).fillMaxWidth()) {
            if (state.notes.isEmpty()) {
                Box(Modifier.fillMaxSize().padding(horizontal = Spacing.screen, vertical = 24.dp), contentAlignment = Alignment.TopCenter) {
                    Text(
                        text = "No notes yet. Jot a thought below — type @ to tag a section or take.",
                        style = MaterialTheme.typography.bodyMedium,
                        color = c.textSecondary,
                    )
                }
            } else {
                LaunchedEffect(scrollTarget, state.notes) {
                    if (scrollTarget == null) return@LaunchedEffect
                    val index = state.notes.indexOfFirst { it.id == scrollTarget }
                    if (index >= 0) { listState.animateScrollToItem(index); onScrolled() }
                }
                LazyColumn(
                    modifier = Modifier.fillMaxSize(),
                    state = listState,
                    contentPadding = PaddingValues(horizontal = Spacing.screen, vertical = 8.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    items(state.notes, key = { it.id }) { note ->
                        NoteBubbleRow(
                            note = note,
                            vm = vm,
                            sections = sections,
                            takes = takes,
                            nowPlaying = nowPlaying,
                            onNavigateToRef = onNavigateToRef,
                        )
                    }
                    item { Spacer(Modifier.height(16.dp)) }
                }
            }

            // Live @mention autocomplete popup pinned at the bottom of the scroll area above composer
            if (mentionMatch != null && (sections.isNotEmpty() || takes.isNotEmpty())) {
                val matchingSections = sections.filter { mentionQuery.isEmpty() || it.displayLabel.contains(mentionQuery, ignoreCase = true) }
                val matchingTakes = takes.filter { mentionQuery.isEmpty() || it.name.contains(mentionQuery, ignoreCase = true) }
                if (matchingSections.isNotEmpty() || matchingTakes.isNotEmpty()) {
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = c.surface,
                        border = BorderStroke(1.dp, c.divider),
                        shadowElevation = 6.dp,
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .fillMaxWidth()
                            .padding(horizontal = Spacing.screen, vertical = 6.dp),
                    ) {
                        Column(Modifier.padding(8.dp)) {
                            Text(
                                text = "REFERENCE A SECTION OR TAKE",
                                style = MaterialTheme.typography.labelSmall.copy(
                                    fontSize = 10.sp,
                                    fontWeight = FontWeight.Bold,
                                    letterSpacing = 0.8.sp,
                                ),
                                color = c.textTertiary,
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
                            )
                            matchingSections.take(4).forEach { sec ->
                                Surface(
                                    onClick = {
                                        val replaced = draft.replace(MentionTriggerRegex, "@${sec.displayLabel} ")
                                        vm.updateDraftText(replaced)
                                    },
                                    shape = RoundedCornerShape(10.dp),
                                    color = Color.Transparent,
                                    modifier = Modifier.fillMaxWidth(),
                                ) {
                                    Text(
                                        text = "@${sec.displayLabel}",
                                        style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold, fontSize = 13.sp),
                                        color = c.accent,
                                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 6.dp),
                                    )
                                }
                            }
                            matchingTakes.take(3).forEach { take ->
                                Surface(
                                    onClick = {
                                        val replaced = draft.replace(MentionTriggerRegex, "@${take.name} ")
                                        vm.updateDraftText(replaced)
                                    },
                                    shape = RoundedCornerShape(10.dp),
                                    color = Color.Transparent,
                                    modifier = Modifier.fillMaxWidth(),
                                ) {
                                    Text(
                                        text = "@${take.name}",
                                        style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold, fontSize = 13.sp),
                                        color = c.accent2,
                                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 6.dp),
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }

        // Pinned bottom composer bar matching Capture.html
        HorizontalDivider(color = c.divider, thickness = 1.dp)
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .background(c.bg.copy(alpha = 0.96f))
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (editingNoteId != null) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text("Editing note", style = MaterialTheme.typography.labelSmall, color = c.accent)
                    Text(
                        "Cancel",
                        style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.SemiBold),
                        color = c.textSecondary,
                        modifier = Modifier.clickable { vm.cancelNote() },
                    )
                }
            }
            if (state is NotesState.MediaAttached) {
                Box(Modifier.padding(start = 4.dp)) {
                    NotePhotoThumbnail(state.mediaUri)
                    IconAction(Icons.Filled.Close, "Remove photo", onClick = vm::removeMedia, modifier = Modifier.align(Alignment.TopEnd), filled = true)
                }
            }
            if (state is NotesState.VoiceRecording) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 4.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Icon(SongPadIcons.Mic, null, tint = c.record, modifier = Modifier.size(18.dp))
                        Text("Recording voice note…", style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold), color = c.record)
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        SecondaryButton("Cancel", onClick = vm::cancelVoiceNote)
                        IconAction(SongPadIcons.Check, "Save voice note", onClick = vm::stopVoiceNote, accentFilled = true)
                    }
                }
            } else {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    if (canAttach) {
                        Surface(
                            onClick = { photoLauncher.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
                            shape = CircleShape,
                            color = c.surface,
                            border = BorderStroke(1.dp, c.divider),
                            modifier = Modifier.size(38.dp),
                        ) {
                            Box(contentAlignment = Alignment.Center) {
                                Icon(Icons.Filled.AddPhotoAlternate, "Attach photo", tint = c.textSecondary, modifier = Modifier.size(18.dp))
                            }
                        }
                        Surface(
                            onClick = {
                                if (state !is NotesState.Composing) vm.composeNote(draft)
                                val granted = ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
                                if (granted) vm.beginVoiceNote() else micLauncher.launch(Manifest.permission.RECORD_AUDIO)
                            },
                            shape = CircleShape,
                            color = c.surface,
                            border = BorderStroke(1.dp, c.divider),
                            modifier = Modifier.size(38.dp),
                        ) {
                            Box(contentAlignment = Alignment.Center) {
                                Icon(SongPadIcons.Mic, "Record voice note", tint = c.textSecondary, modifier = Modifier.size(16.dp))
                            }
                        }
                    }

                    // Pill input field with multi-line internal scrolling so text is never buried
                    Surface(
                        shape = RoundedCornerShape(22.dp),
                        color = c.surface,
                        border = BorderStroke(1.dp, if (state is NotesState.InvalidEmpty) c.destructive else c.divider),
                        modifier = Modifier.weight(1f),
                    ) {
                        BasicTextField(
                            value = draft,
                            onValueChange = { vm.updateDraftText(it) },
                            textStyle = MaterialTheme.typography.bodyMedium.copy(
                                color = c.text,
                                fontSize = 14.sp,
                                lineHeight = 20.sp,
                            ),
                            cursorBrush = SolidColor(c.accent),
                            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
                            maxLines = 4,
                            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp),
                            decorationBox = { innerTextField ->
                                Box(contentAlignment = Alignment.CenterStart) {
                                    if (draft.isEmpty()) {
                                        Text(
                                            text = "Jot a note… (@section to link)",
                                            style = MaterialTheme.typography.bodyMedium.copy(fontSize = 14.sp),
                                            color = c.textTertiary,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                    }
                                    innerTextField()
                                }
                            },
                        )
                    }

                    val canSend = draft.isNotBlank() || state is NotesState.MediaAttached
                    Surface(
                        onClick = {
                            if (state !is NotesState.Composing && state !is NotesState.MediaAttached) {
                                vm.composeNote(draft)
                            }
                            vm.saveNote()
                        },
                        enabled = canSend,
                        shape = CircleShape,
                        color = if (canSend) c.accent else c.surface,
                        contentColor = if (canSend) c.onAccent else c.textTertiary,
                        border = if (canSend) null else BorderStroke(1.dp, c.divider),
                        modifier = Modifier.size(38.dp),
                    ) {
                        Box(contentAlignment = Alignment.Center) {
                            Icon(SongPadIcons.Check, "Save note", modifier = Modifier.size(16.dp))
                        }
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun NoteBubbleRow(
    note: Note,
    vm: SongDetailViewModel,
    sections: List<Section>,
    takes: List<Take>,
    nowPlaying: NowPlaying?,
    onNavigateToRef: (SongDetailTab, String) -> Unit,
) {
    val c = SongPadTheme.colors
    val isVoice = note.voiceTakeId != null
    val voiceTake = remember(note.voiceTakeId, takes) { takes.firstOrNull { it.id == note.voiceTakeId } }
    val isPlayingVoice = voiceTake != null && nowPlaying?.take?.id == voiceTake.id && nowPlaying.isPlaying

    val bubbleShape = RoundedCornerShape(
        topStart = 22.dp,
        topEnd = 22.dp,
        bottomEnd = 6.dp,
        bottomStart = 22.dp,
    )
    val bubbleBg = if (isVoice) c.accent2_100 else c.accent100
    val bubbleText = if (isVoice) c.accent2_800 else c.accent800
    val bubbleBorder = if (isVoice) c.accent2.copy(alpha = 0.35f) else c.accent200

    Column(
        modifier = Modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.End,
    ) {
        Surface(
            shape = bubbleShape,
            color = bubbleBg,
            border = BorderStroke(1.dp, bubbleBorder),
            modifier = Modifier
                .widthIn(max = 310.dp)
                .clip(bubbleShape)
                .combinedClickable(
                    onClick = {
                        if (voiceTake != null) {
                            vm.togglePlayPause(voiceTake)
                        } else {
                            vm.showDialog(SongDetailDialog.NoteOptions(note))
                        }
                    },
                    onLongClick = { vm.showDialog(SongDetailDialog.NoteOptions(note)) },
                ),
        ) {
            Column(modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp)) {
                note.mediaUri?.let { uri ->
                    NotePhotoThumbnail(uri, Modifier.padding(bottom = 8.dp))
                }
                if (isVoice) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.padding(bottom = if (note.bodyText.isNotBlank()) 6.dp else 0.dp),
                    ) {
                        Box(
                            modifier = Modifier
                                .size(24.dp)
                                .clip(CircleShape)
                                .background(c.accent2),
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(
                                imageVector = if (isPlayingVoice) SongPadIcons.Pause else Icons.Filled.PlayArrow,
                                contentDescription = if (isPlayingVoice) "Pause voice note" else "Play voice note",
                                tint = c.onAccent,
                                modifier = Modifier.size(14.dp),
                            )
                        }
                        Text(
                            text = if (voiceTake != null) "Voice note · ${DurationFormat.mmss(voiceTake.durationMs)}" else "Voice note",
                            style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold, fontSize = 14.sp),
                            color = bubbleText,
                        )
                    }
                }
                if (note.bodyText.isNotBlank()) {
                    NoteBody(
                        text = note.bodyText,
                        sections = sections,
                        takes = takes,
                        textColor = bubbleText,
                        mentionColor = c.accent,
                        onNavigateToRef = onNavigateToRef,
                    )
                }
            }
        }
        Spacer(Modifier.height(3.dp))
        Row(
            modifier = Modifier.padding(horizontal = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                text = note.meta.updatedAt.relativeTimeLabel(),
                style = MaterialTheme.typography.labelSmall.copy(fontSize = 11.sp),
                color = c.textTertiary,
            )
            if (!isVoice) {
                Text(
                    text = "Edit",
                    style = MaterialTheme.typography.labelSmall.copy(fontSize = 11.sp, fontWeight = FontWeight.Medium),
                    color = c.textTertiary,
                    modifier = Modifier.clickable { vm.composeNote(note.bodyText, note.id) },
                )
            }
            Text(
                text = "Delete",
                style = MaterialTheme.typography.labelSmall.copy(fontSize = 11.sp, fontWeight = FontWeight.Medium),
                color = c.textTertiary,
                modifier = Modifier.clickable { vm.showDialog(SongDetailDialog.ConfirmDeleteNote(note.id)) },
            )
        }
    }
}

@Composable
private fun NoteBody(
    text: String,
    sections: List<Section>,
    takes: List<Take>,
    textColor: Color,
    mentionColor: Color,
    onNavigateToRef: (SongDetailTab, String) -> Unit,
) {
    data class Ref(val tab: SongDetailTab, val id: String)
    val refs = mutableListOf<Ref?>()
    val annotated = buildAnnotatedString {
        var cursor = 0
        for (match in NoteValidation.mentionMatches(text)) {
            append(text.substring(cursor, match.range.first))
            val token = match.groupValues[1].trim()
            val section = sections.firstOrNull { it.displayLabel.equals(token, ignoreCase = true) }
            val take = takes.firstOrNull { it.name.equals(token, ignoreCase = true) }
            val ref = when {
                section != null -> Ref(SongDetailTab.LYRICS, section.id)
                take != null -> Ref(SongDetailTab.TAKES, take.id)
                else -> null
            }
            if (ref != null) {
                withStyle(SpanStyle(color = mentionColor, fontWeight = FontWeight.Bold)) { append(match.value) }
            } else {
                append(match.value)
            }
            refs += ref
            cursor = match.range.last + 1
        }
        append(text.substring(cursor))
    }
    ClickableText(
        text = annotated,
        style = MaterialTheme.typography.bodyMedium.copy(color = textColor, fontSize = 14.sp, lineHeight = 20.sp),
    ) { offset ->
        NoteValidation.mentionMatches(text).forEachIndexed { i, match ->
            if (offset in match.range.first..match.range.last) refs.getOrNull(i)?.let { onNavigateToRef(it.tab, it.id) }
        }
    }
}

@Composable
private fun NotePhotoThumbnail(uriString: String, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val bitmap by produceState<android.graphics.Bitmap?>(initialValue = null, uriString) {
        value = withContext(Dispatchers.IO) {
            runCatching {
                context.contentResolver.openInputStream(android.net.Uri.parse(uriString))?.use { stream ->
                    BitmapFactory.decodeStream(stream, null, BitmapFactory.Options().apply { inSampleSize = 4 })
                }
            }.getOrNull()
        }
    }
    Box(modifier.size(96.dp).clip(RoundedCornerShape(Radii.sm)).background(SongPadTheme.colors.surfaceVariant)) {
        bitmap?.let { Image(it.asImageBitmap(), contentDescription = "Attached photo", modifier = Modifier.fillMaxSize(), contentScale = ContentScale.Crop) }
    }
}
