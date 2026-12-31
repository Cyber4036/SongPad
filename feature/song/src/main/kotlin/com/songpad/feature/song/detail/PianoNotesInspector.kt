package com.songpad.feature.song.detail

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.songpad.core.model.midi.ActivePianoReadout
import com.songpad.core.model.midi.PianoNoteAnalyzer
import com.songpad.core.model.midi.PianoNoteRole
import com.songpad.core.model.midi.PianoNoteTimeline
import com.songpad.core.model.usecase.DurationFormat
import com.songpad.core.ui.components.SeekableWaveform
import com.songpad.core.ui.icons.SongPadIcons
import com.songpad.core.ui.theme.Radii
import com.songpad.core.ui.theme.SongPadFonts
import com.songpad.core.ui.theme.SongPadTheme
import com.songpad.core.ui.theme.rememberIsCompactLandscape
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private val BLACK_PITCH_CLASSES = setOf(1, 3, 6, 8, 10)
private fun Int.isBlackKey(): Boolean = (this % 12) in BLACK_PITCH_CLASSES
private val IVORY_KEY_FILL = Color(0xFFF4F1EC)
private val IVORY_KEY_LABEL = Color(0xFF201E1D).copy(alpha = 0.56f)
private val IVORY_KEY_BORDER = Color.Black.copy(alpha = 0.16f)
private val EBONY_KEY_FILL = Color(0xFF201E1D)
private val DARK_SAGE_HARMONY = Color(0xFF84966A)

/**
 * Unified edge-to-edge bottom Piano Playback Dock:
 * - Collapsed by default: compact header with take title on the left and a warm accent expand pill
 *   displaying the live chord and notes being played + `^` expand chevron on the right, above the
 *   integrated waveform transport bar.
 * - Expanded: top-left live chord pill badge + active melody & harmony notes readout, top-right
 *   `+ Save to Notes` pill + circular minimize (`⌄`) button, tactile 2-octave ivory/ebony keyboard
 *   with Melody/Harmony highlights and tap-to-audition, legend footer, and integrated transport bar.
 */
@Composable
fun PianoPlaybackDock(
    title: String,
    timeline: PianoNoteTimeline,
    isPlaying: Boolean,
    positionMs: Long,
    durationMs: Long,
    progress: Float,
    peaks: FloatArray,
    onPlayPause: () -> Unit,
    onSeek: (Float) -> Unit,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    onSaveToNotes: (() -> Unit)? = null,
    saveToNotesFeedback: String = "Saved ✓",
    onAuditionNote: ((Int) -> Unit)? = null,
    onStopAudition: (() -> Unit)? = null,
) {
    val c = SongPadTheme.colors
    val isCompactLandscape = rememberIsCompactLandscape()
    val scope = rememberCoroutineScope()
    var isMinimized by remember { mutableStateOf(true) }
    var auditionMidi by remember { mutableStateOf<Int?>(null) }
    var justSaved by remember { mutableStateOf(false) }

    // SongPadDark's base accent2 is deep olive (#2B3122) which is too dark for lit keys/text on dark surface;
    // lift it to crisp sage (#84966A) while preserving Light & Melody palettes.
    val harmonyColor = remember(c.isDark, c.accent2) {
        if (c.isDark && c.accent2.luminance() < 0.15f) DARK_SAGE_HARMONY else c.accent2
    }

    val activeRoles = remember(timeline, positionMs, auditionMidi) {
        val base = timeline.activeNoteRolesAt(positionMs)
        val aud = auditionMidi
        if (aud != null) base + (aud to PianoNoteRole.MELODY) else base
    }

    val readout = remember(timeline, positionMs, auditionMidi) {
        val base = timeline.activeReadoutAt(positionMs)
        val aud = auditionMidi
        if (aud != null) {
            val audLabel = PianoNoteAnalyzer.noteLabel(aud)
            base.copy(melodyNotes = (base.melodyNotes + audLabel).distinct())
        } else {
            base
        }
    }

    val collapsedPillLabel = remember(timeline, positionMs, readout) {
        buildCollapsedChordAndNotesLabel(timeline, positionMs, readout)
    }

    val positionLabel = "${DurationFormat.mmss(positionMs)} / ${DurationFormat.mmss(durationMs)}"

    val shape = RoundedCornerShape(if (isMinimized) 26.dp else 20.dp)

    Surface(
        shape = shape,
        color = c.glassFill,
        contentColor = c.text,
        border = BorderStroke(1.dp, c.glassStroke),
        shadowElevation = 8.dp,
        tonalElevation = 0.dp,
        modifier = modifier
            .fillMaxWidth()
            .padding(
                horizontal = if (isCompactLandscape) 12.dp else 14.dp,
                vertical = if (isCompactLandscape) 6.dp else 10.dp,
            )
            .testTag("piano_playback_dock"),
    ) {
        if (isCompactLandscape && isMinimized) {
            // Slim single-row landscape mini-player (~50dp instead of ~98dp!)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 10.dp, vertical = 7.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Surface(
                    onClick = onPlayPause,
                    shape = CircleShape,
                    color = c.accent,
                    contentColor = c.bg,
                    modifier = Modifier
                        .size(34.dp)
                        .testTag("piano_dock_play_pause"),
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Icon(
                            imageVector = if (isPlaying) SongPadIcons.Pause else Icons.Default.PlayArrow,
                            contentDescription = if (isPlaying) "Pause $title" else "Play $title",
                            modifier = Modifier.size(15.dp),
                        )
                    }
                }
                Text(
                    text = title,
                    style = MaterialTheme.typography.labelMedium.copy(
                        fontFamily = SongPadFonts.body,
                        fontWeight = FontWeight.SemiBold,
                        fontSize = 12.sp,
                    ),
                    color = c.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.widthIn(max = 112.dp),
                )
                SeekableWaveform(
                    peaks = peaks,
                    progress = progress,
                    onSeek = onSeek,
                    modifier = Modifier
                        .weight(1f)
                        .height(28.dp),
                    active = true,
                    showPlayhead = true,
                )
                Text(
                    text = positionLabel,
                    style = MaterialTheme.typography.labelSmall.copy(
                        fontFamily = SongPadFonts.body,
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.Medium,
                        fontFeatureSettings = "tnum",
                    ),
                    color = c.text.copy(alpha = 0.72f),
                    maxLines = 1,
                )
                Surface(
                    onClick = { isMinimized = false },
                    shape = RoundedCornerShape(Radii.pill),
                    color = c.accent100,
                    contentColor = c.accent800,
                    border = BorderStroke(1.dp, c.accent.copy(alpha = 0.40f)),
                    modifier = Modifier
                        .widthIn(max = 140.dp)
                        .testTag("piano_expand_pill"),
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 9.dp, vertical = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Text(
                            text = collapsedPillLabel,
                            style = MaterialTheme.typography.labelSmall.copy(
                                fontFamily = SongPadFonts.body,
                                fontWeight = FontWeight.SemiBold,
                                fontSize = 11.5.sp,
                            ),
                            color = c.accent800,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f, fill = false),
                        )
                        Icon(
                            imageVector = Icons.Default.KeyboardArrowUp,
                            contentDescription = "Expand piano view",
                            tint = c.accent800,
                            modifier = Modifier.size(14.dp),
                        )
                    }
                }
                IconButton(
                    onClick = {
                        onStopAudition?.invoke()
                        onDismiss()
                    },
                    modifier = Modifier
                        .size(28.dp)
                        .testTag("piano_dock_close"),
                ) {
                    Icon(
                        imageVector = Icons.Default.Close,
                        contentDescription = "Close player",
                        tint = c.text.copy(alpha = 0.55f),
                        modifier = Modifier.size(15.dp),
                    )
                }
            }
            return@Surface
        }

        Column(modifier = Modifier.fillMaxWidth()) {

        AnimatedContent(
            targetState = isMinimized,
            transitionSpec = { fadeIn(tween(160)) togetherWith fadeOut(tween(120)) },
            label = "piano_dock_mode",
        ) { minimized ->
            if (minimized) {
                MinimizedDockHeader(
                    title = title,
                    pillLabel = collapsedPillLabel,
                    onExpand = { isMinimized = false },
                )
            } else {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = 14.dp, end = 14.dp, top = 10.dp, bottom = 4.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    // ── Top Row: Left = Chord & Notes readout | Right = + Save to Notes + Minimize ──
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween,
                    ) {
                        LiveChordAndNotesReadout(
                            readout = readout,
                            fallbackChord = timeline.phrases.firstOrNull()?.chordName,
                            fallbackTitle = title,
                            hasNotes = timeline.isNotEmpty,
                            harmonyColor = harmonyColor,
                            modifier = Modifier
                                .weight(1f)
                                .padding(end = 8.dp),
                        )

                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            if (onSaveToNotes != null && timeline.isNotEmpty) {
                                Surface(
                                    onClick = {
                                        onSaveToNotes()
                                        justSaved = true
                                        scope.launch {
                                            delay(2_000L)
                                            justSaved = false
                                        }
                                    },
                                    shape = RoundedCornerShape(Radii.pill),
                                    color = c.accent2_100,
                                    contentColor = c.accent2_800,
                                    modifier = Modifier.testTag("piano_save_to_notes_button"),
                                ) {
                                    Text(
                                        text = if (justSaved) saveToNotesFeedback else "+ Save to Notes",
                                        style = MaterialTheme.typography.labelSmall.copy(
                                            fontFamily = SongPadFonts.body,
                                            fontWeight = FontWeight.SemiBold,
                                            fontSize = 11.sp,
                                        ),
                                        maxLines = 1,
                                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp),
                                    )
                                }
                            }

                            Surface(
                                onClick = {
                                    isMinimized = true
                                    onStopAudition?.invoke()
                                },
                                shape = CircleShape,
                                color = c.bg,
                                contentColor = c.text,
                                border = BorderStroke(1.dp, c.divider),
                                modifier = Modifier
                                    .size(28.dp)
                                    .testTag("piano_minimize_button"),
                            ) {
                                Box(contentAlignment = Alignment.Center) {
                                    Icon(
                                        imageVector = Icons.Default.KeyboardArrowDown,
                                        contentDescription = "Minimize piano view",
                                        modifier = Modifier.size(16.dp),
                                    )
                                }
                            }
                        }
                    }

                    // ── Tactile 2-Octave Live Keyboard ──
                    LivePlaybackKeyboard(
                        minNote = timeline.minKeyboardNote,
                        maxNote = timeline.maxKeyboardNote,
                        activeRoles = activeRoles,
                        harmonyColor = harmonyColor,
                        keyboardHeight = if (isCompactLandscape) 66.dp else 88.dp,
                        onKeyTap = { midi ->
                            auditionMidi = midi
                            onAuditionNote?.invoke(midi)
                            scope.launch {
                                delay(260L)
                                if (auditionMidi == midi) auditionMidi = null
                            }
                        },
                        modifier = Modifier.fillMaxWidth(),
                    )

                    // ── Legend Footer: ● Melody  ● Harmony ... Tap any key to audition ──
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 2.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween,
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                        ) {
                            LegendDot(color = c.accent, label = "Melody")
                            LegendDot(color = harmonyColor, label = "Harmony")
                        }
                        Text(
                            text = if (onAuditionNote != null) "Tap any key to audition" else "${timeline.notes.size} notes",
                            style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.5.sp),
                            color = c.text.copy(alpha = 0.65f),
                        )
                    }
                }
            }
        }

        // ── Integrated Transport Bar inside the same surface dock ──
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = 14.dp, end = 10.dp, top = 6.dp, bottom = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Surface(
                onClick = onPlayPause,
                shape = CircleShape,
                color = c.accent,
                contentColor = c.bg,
                modifier = Modifier
                    .size(38.dp)
                    .testTag("piano_dock_play_pause"),
            ) {
                Box(contentAlignment = Alignment.Center) {
                    Icon(
                        imageVector = if (isPlaying) SongPadIcons.Pause else Icons.Default.PlayArrow,
                        contentDescription = if (isPlaying) "Pause $title" else "Play $title",
                        modifier = Modifier.size(16.dp),
                    )
                }
            }

            SeekableWaveform(
                peaks = peaks,
                progress = progress,
                onSeek = onSeek,
                modifier = Modifier
                    .weight(1f)
                    .height(34.dp),
                active = true,
                showPlayhead = true,
            )

            Text(
                text = positionLabel,
                style = MaterialTheme.typography.labelSmall.copy(
                    fontFamily = SongPadFonts.body,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    fontFeatureSettings = "tnum",
                ),
                color = c.text.copy(alpha = 0.72f),
                maxLines = 1,
            )

            IconButton(
                onClick = {
                    onStopAudition?.invoke()
                    onDismiss()
                },
                modifier = Modifier
                    .size(30.dp)
                    .testTag("piano_dock_close"),
            ) {
                Icon(
                    imageVector = Icons.Default.Close,
                    contentDescription = "Close player",
                    tint = c.text.copy(alpha = 0.55f),
                    modifier = Modifier.size(16.dp),
                )
            }
        }
        }
    }
}

/**
 * Formats the collapsed expand pill label from the live chord and notes being played,
 * falling back to the nearest played/upcoming cluster or note in the take so it always
 * shows musical note/chord info rather than static UI copy.
 */
private fun buildCollapsedChordAndNotesLabel(
    timeline: PianoNoteTimeline,
    positionMs: Long,
    readout: ActivePianoReadout,
): String {
    val activeNotes = (readout.melodyNotes + readout.harmonyNotes).distinct()
    val liveChord = readout.chordLabel
    if (liveChord != null && activeNotes.isNotEmpty()) {
        return "$liveChord · ${activeNotes.take(4).joinToString(" ")}"
    }
    if (activeNotes.isNotEmpty()) {
        return activeNotes.take(4).joinToString(" · ")
    }
    if (liveChord != null) {
        return liveChord
    }

    // Between notes or paused at 0:00 — show the most recently struck cluster or first cluster in the take
    val cluster = timeline.clusters.lastOrNull { it.startMs <= positionMs }
        ?: timeline.clusters.firstOrNull()
    if (cluster != null) {
        val notes = cluster.notes.map { it.label }.distinct().take(4).joinToString(" ")
        val chord = cluster.chordName
        return when {
            chord != null && notes.isNotEmpty() -> "$chord · $notes"
            chord != null -> chord
            notes.isNotEmpty() -> notes
            else -> "Piano"
        }
    }

    val fallbackNote = timeline.notes.lastOrNull { it.startMs <= positionMs }?.label
        ?: timeline.notes.firstOrNull()?.label
    return fallbackNote ?: "Piano"
}

@Composable
private fun MinimizedDockHeader(
    title: String,
    pillLabel: String,
    onExpand: () -> Unit,
) {
    val c = SongPadTheme.colors

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = 14.dp, end = 14.dp, top = 8.dp, bottom = 2.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(
            text = title,
            style = MaterialTheme.typography.labelMedium.copy(
                fontFamily = SongPadFonts.body,
                fontWeight = FontWeight.Medium,
                fontSize = 12.sp,
            ),
            color = c.textSecondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier
                .weight(1f)
                .padding(end = 10.dp),
        )

        // Warm accent pill matching the Unfiled ("untitled take") container palette
        Surface(
            onClick = onExpand,
            shape = RoundedCornerShape(Radii.pill),
            color = c.accent100,
            contentColor = c.accent800,
            border = BorderStroke(1.dp, c.accent.copy(alpha = 0.40f)),
            modifier = Modifier
                .widthIn(max = 220.dp)
                .testTag("piano_expand_pill"),
        ) {
            Row(
                modifier = Modifier.padding(horizontal = 11.dp, vertical = 5.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp),
            ) {
                Text(
                    text = pillLabel,
                    style = MaterialTheme.typography.labelMedium.copy(
                        fontFamily = SongPadFonts.body,
                        fontWeight = FontWeight.SemiBold,
                        fontSize = 12.sp,
                    ),
                    color = c.accent800,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                Icon(
                    imageVector = Icons.Default.KeyboardArrowUp,
                    contentDescription = "Expand piano view",
                    tint = c.accent800,
                    modifier = Modifier.size(15.dp),
                )
            }
        }
    }
}

@Composable
private fun LiveChordAndNotesReadout(
    readout: ActivePianoReadout,
    fallbackChord: String?,
    fallbackTitle: String,
    hasNotes: Boolean,
    harmonyColor: Color,
    modifier: Modifier = Modifier,
) {
    val c = SongPadTheme.colors
    val badgeText = readout.chordLabel ?: fallbackChord
    val melodyText = if (readout.melodyNotes.isNotEmpty()) {
        readout.melodyNotes.joinToString(" · ")
    } else {
        "—"
    }
    val harmonyText = readout.harmonyNotes.joinToString(" ")

    if (!hasNotes && !readout.hasActiveNotes) {
        Text(
            text = fallbackTitle,
            style = MaterialTheme.typography.labelMedium.copy(
                fontFamily = SongPadFonts.body,
                fontWeight = FontWeight.SemiBold,
                fontSize = 12.5.sp,
            ),
            color = c.textSecondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = modifier,
        )
        return
    }

    Row(
        modifier = modifier,
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(7.dp),
    ) {
        if (badgeText != null) {
            Surface(
                shape = RoundedCornerShape(Radii.pill),
                color = c.accent100,
                contentColor = c.accent800,
                modifier = Modifier.testTag("piano_active_chord_badge"),
            ) {
                Text(
                    text = badgeText,
                    style = MaterialTheme.typography.labelMedium.copy(
                        fontFamily = SongPadFonts.heading,
                        fontWeight = FontWeight.Normal,
                        fontSize = 13.sp,
                    ),
                    maxLines = 1,
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 3.dp),
                )
            }
        }

        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(5.dp),
            modifier = Modifier.weight(1f, fill = false),
        ) {
            Text(
                text = melodyText,
                style = MaterialTheme.typography.labelMedium.copy(
                    fontFamily = SongPadFonts.body,
                    fontWeight = FontWeight.SemiBold,
                    fontSize = 12.5.sp,
                ),
                color = c.accent,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )

            if (harmonyText.isNotEmpty()) {
                Text(
                    text = "|",
                    style = MaterialTheme.typography.labelMedium.copy(fontSize = 12.sp),
                    color = c.text.copy(alpha = 0.35f),
                )
                Text(
                    text = harmonyText,
                    style = MaterialTheme.typography.labelMedium.copy(
                        fontFamily = SongPadFonts.body,
                        fontWeight = FontWeight.SemiBold,
                        fontSize = 12.sp,
                    ),
                    color = harmonyColor,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

@Composable
private fun LegendDot(color: Color, label: String) {
    val c = SongPadTheme.colors
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        Box(
            modifier = Modifier
                .size(7.dp)
                .clip(CircleShape)
                .background(color),
        )
        Text(
            text = label,
            style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.5.sp),
            color = c.text.copy(alpha = 0.72f),
        )
    }
}

@Composable
private fun LivePlaybackKeyboard(
    minNote: Int,
    maxNote: Int,
    activeRoles: Map<Int, PianoNoteRole>,
    harmonyColor: Color,
    onKeyTap: (Int) -> Unit,
    modifier: Modifier = Modifier,
    keyboardHeight: Dp = 88.dp,
) {
    val c = SongPadTheme.colors
    val startNote = if (minNote.isBlackKey()) (minNote - 1).coerceAtLeast(21) else minNote
    val endNote = if (maxNote.isBlackKey()) (maxNote + 1).coerceAtMost(108) else maxNote
    val whiteNotes = remember(startNote, endNote) { (startNote..endNote).filter { !it.isBlackKey() } }
    val whiteIndexByMidi = remember(whiteNotes) {
        whiteNotes.withIndex().associate { (i, midi) -> midi to i }
    }
    val blackNotes = remember(startNote, endNote) { (startNote..endNote).filter { it.isBlackKey() } }

    val blackHeight = keyboardHeight * 0.59f
    val needsScroll = whiteNotes.size > 14
    val scrollState = rememberScrollState()

    BoxWithConstraints(
        modifier = modifier
            .height(keyboardHeight)
            .clip(RoundedCornerShape(12.dp))
            .background(EBONY_KEY_FILL)
            .border(1.dp, c.divider, RoundedCornerShape(12.dp))
            .testTag("piano_live_keyboard"),
    ) {
        val visibleWhites = whiteNotes.size.coerceAtMost(14).coerceAtLeast(1)
        val whiteWidth: Dp = maxWidth / visibleWhites
        val totalWidth: Dp = whiteWidth * whiteNotes.size
        val blackWidth: Dp = whiteWidth * 0.62f

        val containerModifier = if (needsScroll) {
            Modifier
                .horizontalScroll(scrollState)
                .width(totalWidth)
                .fillMaxHeight()
        } else {
            Modifier.fillMaxSize()
        }

        Box(modifier = containerModifier) {
            // White keys layer
            Row(Modifier.fillMaxSize()) {
                whiteNotes.forEach { midi ->
                    val role = activeRoles[midi]
                    val isLit = role != null
                    val label = PianoNoteAnalyzer.noteLabel(midi)
                    val keyFill = when (role) {
                        PianoNoteRole.MELODY -> c.accent
                        PianoNoteRole.HARMONY -> harmonyColor
                        null -> IVORY_KEY_FILL
                    }
                    val labelColor = if (isLit) c.bg else IVORY_KEY_LABEL
                    val pressOffset = if (isLit) 2.dp else 0.dp

                    Box(
                        modifier = Modifier
                            .width(whiteWidth)
                            .fillMaxHeight()
                            .offset(y = pressOffset)
                            .clip(RoundedCornerShape(topStart = 2.dp, topEnd = 2.dp, bottomStart = 8.dp, bottomEnd = 8.dp))
                            .background(keyFill)
                            .border(
                                width = 0.6.dp,
                                color = IVORY_KEY_BORDER,
                                shape = RoundedCornerShape(topStart = 2.dp, topEnd = 2.dp, bottomStart = 8.dp, bottomEnd = 8.dp),
                            )
                            .clickable(
                                interactionSource = remember { MutableInteractionSource() },
                                indication = null,
                                role = Role.Button,
                                onClick = { onKeyTap(midi) },
                            )
                            .semantics { contentDescription = "Piano key $label" }
                            .padding(bottom = 4.dp),
                        contentAlignment = Alignment.BottomCenter,
                    ) {
                        Column(
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(2.dp),
                        ) {
                            if (isLit) {
                                Box(
                                    modifier = Modifier
                                        .size(5.5.dp)
                                        .clip(CircleShape)
                                        .background(c.bg),
                                )
                            }
                            Text(
                                text = label,
                                style = MaterialTheme.typography.labelSmall.copy(
                                    fontFamily = SongPadFonts.body,
                                    fontSize = 8.5.sp,
                                    lineHeight = 9.sp,
                                    fontWeight = FontWeight.Bold,
                                    letterSpacing = (-0.25).sp,
                                ),
                                color = labelColor,
                                maxLines = 1,
                                softWrap = false,
                                overflow = TextOverflow.Visible,
                            )
                        }
                    }
                }
            }

            // Black keys overlay
            blackNotes.forEach { midi ->
                val leftWhiteIdx = whiteIndexByMidi[midi - 1] ?: return@forEach
                val xOffset = whiteWidth * (leftWhiteIdx + 0.68f)
                val role = activeRoles[midi]
                val isLit = role != null
                val keyFill = when (role) {
                    PianoNoteRole.MELODY -> c.accent
                    PianoNoteRole.HARMONY -> harmonyColor
                    null -> EBONY_KEY_FILL
                }
                val pressOffset = if (isLit) 2.dp else 0.dp
                val pitchLabel = PianoNoteAnalyzer.pitchClassName(midi)

                Surface(
                    modifier = Modifier
                        .offset(x = xOffset, y = pressOffset)
                        .width(blackWidth)
                        .height(blackHeight)
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = null,
                            role = Role.Button,
                            onClick = { onKeyTap(midi) },
                        )
                        .semantics { contentDescription = "Piano key ${PianoNoteAnalyzer.noteLabel(midi)}" },
                    shape = RoundedCornerShape(topStart = 2.dp, topEnd = 2.dp, bottomStart = 6.dp, bottomEnd = 6.dp),
                    color = keyFill,
                    shadowElevation = if (isLit) 2.dp else 3.dp,
                ) {
                    if (isLit) {
                        Box(
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(bottom = 4.dp),
                            contentAlignment = Alignment.BottomCenter,
                        ) {
                            Text(
                                text = pitchLabel,
                                style = MaterialTheme.typography.labelSmall.copy(
                                    fontFamily = SongPadFonts.body,
                                    fontSize = 7.5.sp,
                                    lineHeight = 8.sp,
                                    fontWeight = FontWeight.Bold,
                                    letterSpacing = (-0.2).sp,
                                ),
                                color = c.bg,
                                maxLines = 1,
                                softWrap = false,
                                overflow = TextOverflow.Visible,
                            )
                        }
                    }
                }
            }
        }
    }
}
