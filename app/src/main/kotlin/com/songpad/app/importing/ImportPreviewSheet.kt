package com.songpad.app.importing

import android.media.MediaPlayer
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Pause
import androidx.compose.material.icons.outlined.PlayArrow
import androidx.compose.material.icons.outlined.WarningAmber
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.songpad.core.model.export.ImportDestination
import com.songpad.core.model.export.ImportFileKind
import com.songpad.core.model.export.StagedImportItem
import com.songpad.core.model.song.Song
import com.songpad.core.model.usecase.DurationFormat
import com.songpad.core.ui.components.FilterPill
import com.songpad.core.ui.components.PrimaryButton
import com.songpad.core.ui.components.SecondaryButton
import com.songpad.core.ui.components.SongPadBottomSheet
import com.songpad.core.ui.components.TagChip
import com.songpad.core.ui.components.TagTone
import com.songpad.core.ui.theme.Radii
import com.songpad.core.ui.theme.SongPadTheme

enum class DestinationMode { UNFILED, NEW_SONG, EXISTING_SONG }

data class ImportFlowUiState(
    val isStaging: Boolean = false,
    val isImporting: Boolean = false,
    val stagedItems: List<StagedImportItem> = emptyList(),
    val stageErrors: List<String> = emptyList(),
    val destinationMode: DestinationMode = DestinationMode.UNFILED,
    val newSongName: String = "",
    val selectedSongId: String? = null,
    val completionTitle: String? = null,
    val completionBody: String? = null,
    val completedSongId: String? = null,
    val isError: Boolean = false,
) {
    val isOpen: Boolean
        get() = isStaging || isImporting || stagedItems.isNotEmpty() || stageErrors.isNotEmpty() || completionTitle != null

    val hasNonBundleItems: Boolean
        get() = stagedItems.any { it.kind != ImportFileKind.SONG_BUNDLE }

    fun toDestination(): ImportDestination = when (destinationMode) {
        DestinationMode.UNFILED -> ImportDestination.Unfiled
        DestinationMode.NEW_SONG -> ImportDestination.NewSong(newSongName.trim())
        DestinationMode.EXISTING_SONG -> selectedSongId?.let { ImportDestination.ExistingSong(it) } ?: ImportDestination.Unfiled
    }
}

/**
 * Unified Import Preview Sheet:
 * Shows staged items from Share Sheet, Open With, or in-app multi-file picker with audio preview,
 * duplicate warnings, and destination selection before committing.
 */
@Composable
fun UnifiedImportPreviewSheet(
    state: ImportFlowUiState,
    songs: List<Song>,
    onRemoveItem: (String) -> Unit,
    onSelectDestinationMode: (DestinationMode) -> Unit,
    onChangeNewSongName: (String) -> Unit,
    onSelectSongId: (String) -> Unit,
    onConfirmImport: () -> Unit,
    onOpenCompletedSong: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    val c = SongPadTheme.colors
    var playingItemId by remember { mutableStateOf<String?>(null) }
    var mediaPlayer by remember { mutableStateOf<MediaPlayer?>(null) }

    fun stopPreview() {
        runCatching {
            mediaPlayer?.stop()
            mediaPlayer?.release()
        }
        mediaPlayer = null
        playingItemId = null
    }

    fun togglePreview(item: StagedImportItem) {
        if (playingItemId == item.id) {
            stopPreview()
            return
        }
        stopPreview()
        runCatching {
            val mp = MediaPlayer().apply {
                setDataSource(item.stagedPath)
                setOnCompletionListener { stopPreview() }
                prepare()
                start()
            }
            mediaPlayer = mp
            playingItemId = item.id
        }.onFailure {
            stopPreview()
        }
    }

    DisposableEffect(Unit) {
        onDispose { stopPreview() }
    }

    val sheetTitle = when {
        state.isStaging -> "Inspecting files…"
        state.isImporting -> "Importing…"
        state.completionTitle != null -> if (state.isError) "Import issue" else "Import complete"
        state.stagedItems.size > 1 -> "Import ${state.stagedItems.size} files"
        else -> "Import into SongPad"
    }

    SongPadBottomSheet(
        onDismiss = {
            stopPreview()
            onDismiss()
        },
        title = sheetTitle,
        subtitle = if (!state.isStaging && !state.isImporting && state.completionTitle == null && state.stagedItems.isNotEmpty()) {
            "Review detected files and choose where to place them."
        } else {
            null
        },
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(max = 520.dp)
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            if (state.isStaging || state.isImporting) {
                LinearProgressIndicator(modifier = Modifier.fillMaxWidth(), color = c.accent)
                Text(
                    text = if (state.isStaging) {
                        "Reading metadata and checking for duplicates…"
                    } else {
                        "Copying files into SongPad library and building waveforms…"
                    },
                    style = MaterialTheme.typography.bodySmall,
                    color = c.textSecondary,
                )
                Spacer(Modifier.height(8.dp))
                return@Column
            }

            if (state.completionTitle != null) {
                Surface(
                    shape = RoundedCornerShape(Radii.card),
                    color = if (state.isError) c.accent100 else c.surface,
                    border = BorderStroke(1.dp, if (state.isError) c.accent else c.divider),
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(
                            text = state.completionTitle,
                            style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.SemiBold),
                            color = if (state.isError) c.accent800 else c.success,
                        )
                        if (!state.completionBody.isNullOrBlank()) {
                            Text(
                                text = state.completionBody,
                                style = MaterialTheme.typography.bodySmall,
                                color = if (state.isError) c.accent800 else c.textSecondary,
                            )
                        }
                    }
                }
                if (state.completedSongId != null) {
                    PrimaryButton(
                        text = "Open song",
                        onClick = {
                            stopPreview()
                            onOpenCompletedSong(state.completedSongId)
                        },
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
                SecondaryButton(
                    text = "Done",
                    onClick = {
                        stopPreview()
                        onDismiss()
                    },
                    modifier = Modifier.fillMaxWidth(),
                )
                return@Column
            }

            if (state.stageErrors.isNotEmpty()) {
                Surface(
                    shape = RoundedCornerShape(Radii.card),
                    color = c.accent100,
                    border = BorderStroke(1.dp, c.accent),
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        state.stageErrors.forEach { err ->
                            Text(err, style = MaterialTheme.typography.bodySmall, color = c.accent800)
                        }
                    }
                }
            }

            state.stagedItems.forEach { item ->
                StagedItemCard(
                    item = item,
                    isPlaying = playingItemId == item.id,
                    canRemove = state.stagedItems.size > 1,
                    onTogglePlay = { togglePreview(item) },
                    onRemove = {
                        if (playingItemId == item.id) stopPreview()
                        onRemoveItem(item.id)
                    },
                )
            }

            if (state.stagedItems.isNotEmpty() && state.hasNonBundleItems) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        text = "Destination",
                        style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.SemiBold),
                        color = c.text,
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        FilterPill(
                            text = "Unfiled",
                            selected = state.destinationMode == DestinationMode.UNFILED,
                            onClick = { onSelectDestinationMode(DestinationMode.UNFILED) },
                        )
                        FilterPill(
                            text = "New song",
                            selected = state.destinationMode == DestinationMode.NEW_SONG,
                            onClick = { onSelectDestinationMode(DestinationMode.NEW_SONG) },
                        )
                        if (songs.isNotEmpty()) {
                            FilterPill(
                                text = "Existing song",
                                selected = state.destinationMode == DestinationMode.EXISTING_SONG,
                                onClick = { onSelectDestinationMode(DestinationMode.EXISTING_SONG) },
                            )
                        }
                    }

                    when (state.destinationMode) {
                        DestinationMode.UNFILED -> {
                            Text(
                                text = "Saves to your Library so you can organize it into a song later.",
                                style = MaterialTheme.typography.bodySmall,
                                color = c.textSecondary,
                            )
                        }
                        DestinationMode.NEW_SONG -> {
                            OutlinedTextField(
                                value = state.newSongName,
                                onValueChange = onChangeNewSongName,
                                label = { Text("New song title") },
                                singleLine = true,
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                        DestinationMode.EXISTING_SONG -> {
                            Surface(
                                shape = RoundedCornerShape(Radii.card),
                                color = c.surface,
                                border = BorderStroke(1.dp, c.divider),
                                modifier = Modifier.fillMaxWidth(),
                            ) {
                                Column {
                                    songs.take(8).forEachIndexed { idx, song ->
                                        if (idx > 0) HorizontalDivider(color = c.divider.copy(alpha = 0.5f))
                                        val selected = state.selectedSongId == song.id
                                        Row(
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .clickable { onSelectSongId(song.id) }
                                                .padding(horizontal = 14.dp, vertical = 12.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.SpaceBetween,
                                        ) {
                                            Text(
                                                text = song.name,
                                                style = MaterialTheme.typography.bodyMedium.copy(
                                                    fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                                ),
                                                color = if (selected) c.accent else c.text,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                                modifier = Modifier.weight(1f),
                                            )
                                            if (selected) {
                                                Icon(
                                                    imageVector = Icons.Outlined.Check,
                                                    contentDescription = "Selected",
                                                    tint = c.accent,
                                                    modifier = Modifier.size(18.dp),
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            if (state.stagedItems.isNotEmpty()) {
                val canCommit = state.destinationMode != DestinationMode.EXISTING_SONG || state.selectedSongId != null
                val buttonLabel = when {
                    state.stagedItems.size > 1 -> "Import ${state.stagedItems.size} files"
                    state.stagedItems.single().kind == ImportFileKind.SONG_BUNDLE -> "Import song project"
                    state.stagedItems.single().kind == ImportFileKind.MIDI -> "Import MIDI take"
                    state.stagedItems.single().kind == ImportFileKind.AUDIO -> "Import audio take"
                    else -> "Import lyrics"
                }
                Spacer(Modifier.height(4.dp))
                PrimaryButton(
                    text = buttonLabel,
                    enabled = canCommit,
                    onClick = {
                        stopPreview()
                        onConfirmImport()
                    },
                    modifier = Modifier.fillMaxWidth(),
                )
            }
            SecondaryButton(
                text = "Cancel",
                onClick = {
                    stopPreview()
                    onDismiss()
                },
                modifier = Modifier.fillMaxWidth(),
            )
        }
    }
}

@Composable
private fun StagedItemCard(
    item: StagedImportItem,
    isPlaying: Boolean,
    canRemove: Boolean,
    onTogglePlay: () -> Unit,
    onRemove: () -> Unit,
) {
    val c = SongPadTheme.colors
    Surface(
        shape = RoundedCornerShape(Radii.card),
        color = c.surface,
        border = BorderStroke(1.dp, c.divider),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.fillMaxWidth(),
            ) {
                if (item.kind == ImportFileKind.AUDIO) {
                    Surface(
                        onClick = onTogglePlay,
                        shape = CircleShape,
                        color = if (isPlaying) c.accent else c.accent100,
                        contentColor = if (isPlaying) c.onAccent else c.accent800,
                        modifier = Modifier.size(38.dp),
                    ) {
                        Icon(
                            imageVector = if (isPlaying) Icons.Outlined.Pause else Icons.Outlined.PlayArrow,
                            contentDescription = if (isPlaying) "Pause preview" else "Preview audio",
                            modifier = Modifier.padding(8.dp),
                        )
                    }
                }
                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        TagChip(text = item.kind.badge(), tone = TagTone.Accent)
                        Text(
                            text = item.bundleSongName ?: item.suggestedTitle,
                            style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.SemiBold),
                            color = c.text,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    Text(
                        text = item.metadataLine(),
                        style = MaterialTheme.typography.bodySmall,
                        color = c.textSecondary,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                if (canRemove) {
                    IconButton(onClick = onRemove, modifier = Modifier.size(32.dp)) {
                        Icon(
                            imageVector = Icons.Outlined.Close,
                            contentDescription = "Remove file",
                            tint = c.textTertiary,
                            modifier = Modifier.size(18.dp),
                        )
                    }
                }
            }
            if (!item.duplicateWarning.isNullOrBlank()) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Icon(
                        imageVector = Icons.Outlined.WarningAmber,
                        contentDescription = null,
                        tint = c.accent,
                        modifier = Modifier.size(16.dp),
                    )
                    Text(
                        text = item.duplicateWarning!!,
                        style = MaterialTheme.typography.bodySmall,
                        color = c.accent800,
                    )
                }
            }
        }
    }
}

private fun ImportFileKind.badge(): String = when (this) {
    ImportFileKind.SONG_BUNDLE -> "SONGPAD"
    ImportFileKind.AUDIO -> "AUDIO"
    ImportFileKind.MIDI -> "MIDI"
    ImportFileKind.LYRICS -> "LYRICS"
}

private fun StagedImportItem.metadataLine(): String = when (kind) {
    ImportFileKind.SONG_BUNDLE -> buildList {
        if (bundleTakeCount > 0) add("$bundleTakeCount take${if (bundleTakeCount == 1) "" else "s"}")
        if (bundleSectionCount > 0) add("$bundleSectionCount section${if (bundleSectionCount == 1) "" else "s"}")
        if (bundleNoteCount > 0) add("$bundleNoteCount note${if (bundleNoteCount == 1) "" else "s"}")
        add(formatSize(byteSize))
    }.joinToString(" · ")
    ImportFileKind.AUDIO -> "${DurationFormat.mmss(durationMs)} · ${formatSize(byteSize)} · $displayName"
    ImportFileKind.MIDI -> "$midiNoteCount note${if (midiNoteCount == 1) "" else "s"} · ${DurationFormat.mmss(durationMs)} · ${formatSize(byteSize)}"
    ImportFileKind.LYRICS -> lyricsPreviewSnippet?.takeIf { it.isNotBlank() } ?: "$bundleSectionCount section${if (bundleSectionCount == 1) "" else "s"} · ${formatSize(byteSize)}"
}

private fun formatSize(bytes: Long): String = when {
    bytes < 1024 -> "$bytes B"
    bytes < 1024 * 1024 -> "${bytes / 1024} KB"
    else -> "%.1f MB".format(bytes / (1024.0 * 1024.0))
}
