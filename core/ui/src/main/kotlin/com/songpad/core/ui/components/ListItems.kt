package com.songpad.core.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.songpad.core.ui.icons.SongPadIcons
import com.songpad.core.ui.theme.Dimens
import com.songpad.core.ui.theme.Radii
import com.songpad.core.ui.theme.SongPadFonts
import com.songpad.core.ui.theme.SongPadTheme
import com.songpad.core.ui.theme.Spacing

@OptIn(ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)
@Composable
fun SongListItem(
    name: String,
    statusLabel: String?,
    metaLine: String,
    isFavorite: Boolean,
    onClick: () -> Unit,
    onToggleFavorite: () -> Unit,
    modifier: Modifier = Modifier,
    takeLabel: String? = null,
    lyricLabel: String? = null,
    statusTone: TagTone = TagTone.Accent2,
    onMoreClick: (() -> Unit)? = null,
    onLongClick: (() -> Unit)? = onMoreClick,
) {
    val c = SongPadTheme.colors
    val shape = RoundedCornerShape(Radii.lg)
    Surface(
        shape = shape,
        color = c.surface,
        contentColor = c.text,
        shadowElevation = 2.dp,
        modifier = modifier
            .fillMaxWidth()
            .clip(shape)
            .combinedClickable(
                onClick = onClick,
                onLongClick = onLongClick,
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
                    name,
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
                        imageVector = if (isFavorite) SongPadIcons.StarFilled else SongPadIcons.StarOutline,
                        contentDescription = if (isFavorite) "Remove from favorites" else "Add to favorites",
                        tint = if (isFavorite) c.accent else c.text.copy(alpha = 0.40f),
                        modifier = Modifier.size(18.dp),
                    )
                }
                if (onMoreClick != null) {
                    IconButton(
                        onClick = onMoreClick,
                        modifier = Modifier.size(32.dp),
                    ) {
                        Icon(
                            imageVector = SongPadIcons.MoreHoriz,
                            contentDescription = "More options for $name",
                            tint = c.text.copy(alpha = 0.55f),
                            modifier = Modifier.size(18.dp),
                        )
                    }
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
                    if (takeLabel != null) TagChip(takeLabel, tone = TagTone.Neutral)
                    if (lyricLabel != null) TagChip(lyricLabel, tone = TagTone.Neutral)
                    if (statusLabel != null) TagChip(statusLabel, tone = statusTone)
                }
                Text(
                    metaLine,
                    style = MaterialTheme.typography.bodySmall.copy(fontSize = 11.sp),
                    color = c.text.copy(alpha = 0.50f),
                    maxLines = 1,
                )
            }
        }
    }
}

/**
 * Capture.html "Unfiled — nice catch" warm accent container for unassigned takes at the top of the Library.
 */
@Composable
fun UnfiledTakesContainer(
    modifier: Modifier = Modifier,
    headerAction: (@Composable () -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val c = SongPadTheme.colors
    Surface(
        shape = RoundedCornerShape(24.dp),
        color = c.accent100,
        contentColor = c.text,
        shadowElevation = if (c.isDark) 0.dp else 1.dp,
        modifier = modifier.fillMaxWidth(),
    ) {
        Column(
            modifier = Modifier.padding(horizontal = 15.dp, vertical = 13.dp),
            verticalArrangement = Arrangement.spacedBy(9.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(
                    "UNFILED — NICE CATCH",
                    style = MaterialTheme.typography.labelSmall.copy(
                        fontSize = 10.5.sp,
                        letterSpacing = 1.1.sp,
                        fontWeight = FontWeight.SemiBold,
                    ),
                    color = c.accent800,
                )
                headerAction?.invoke()
            }
            content()
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun UnfiledTakeRow(
    name: String,
    metaLine: String,
    isPlaying: Boolean,
    onPlayPause: () -> Unit,
    onAssignToSong: () -> Unit,
    modifier: Modifier = Modifier,
    onMoreClick: (() -> Unit)? = null,
    onLongClick: (() -> Unit)? = onMoreClick,
    selectionMode: Boolean = false,
    selected: Boolean = false,
    onSelect: () -> Unit = onPlayPause,
) {
    val c = SongPadTheme.colors
    val rowContent: @Composable () -> Unit = {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .then(
                    if (selectionMode) {
                        Modifier
                            .defaultMinSize(minHeight = 48.dp)
                            .padding(horizontal = 8.dp, vertical = 6.dp)
                    } else {
                        Modifier
                    },
                ),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (selectionMode) {
                SelectionCircleIndicator(
                    selected = selected,
                    contentDescription = if (selected) "Selected $name" else "Select $name",
                    size = 28.dp,
                )
            } else {
                Surface(
                    onClick = onPlayPause,
                    shape = CircleShape,
                    color = c.accent,
                    contentColor = c.bg,
                    modifier = Modifier.size(32.dp),
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Icon(
                            if (isPlaying) SongPadIcons.Pause else Icons.Default.PlayArrow,
                            contentDescription = if (isPlaying) "Pause $name" else "Play $name",
                            modifier = Modifier.size(15.dp),
                        )
                    }
                }
            }
            Column(
                modifier = Modifier
                    .weight(1f)
                    .then(
                        if (selectionMode) {
                            Modifier.padding(vertical = 2.dp)
                        } else {
                            Modifier
                                .clip(RoundedCornerShape(Radii.sm))
                                .combinedClickable(
                                    onClick = onPlayPause,
                                    onLongClick = onLongClick ?: onMoreClick,
                                )
                                .padding(vertical = 2.dp)
                        },
                    ),
            ) {
                Text(
                    name,
                    style = MaterialTheme.typography.titleSmall.copy(
                        fontFamily = SongPadFonts.heading,
                        fontWeight = FontWeight.Normal,
                        fontSize = 15.sp,
                    ),
                    color = c.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    metaLine,
                    style = MaterialTheme.typography.bodySmall.copy(fontSize = 11.sp),
                    color = c.text.copy(alpha = 0.60f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            if (!selectionMode) {
                TonalAddToSongPill(onClick = onAssignToSong)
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
                                contentDescription = "Options for $name",
                                tint = c.text.copy(alpha = 0.65f),
                                modifier = Modifier.size(18.dp),
                            )
                        }
                    }
                }
            }
        }
    }

    if (selectionMode) {
        Surface(
            shape = RoundedCornerShape(Radii.md),
            color = if (selected) c.surface else Color.Transparent,
            border = BorderStroke(
                width = if (selected) 1.5.dp else 1.dp,
                color = if (selected) c.accent else c.accent.copy(alpha = 0.28f),
            ),
            modifier = modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(Radii.md))
                .clickable(onClick = onSelect),
        ) {
            rowContent()
        }
    } else {
        Box(modifier = modifier.fillMaxWidth()) {
            rowContent()
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun UnfiledLyricsRow(
    name: String,
    metaLine: String,
    onClick: () -> Unit,
    onAssignToSong: () -> Unit,
    modifier: Modifier = Modifier,
    onMoreClick: (() -> Unit)? = null,
    onLongClick: (() -> Unit)? = onMoreClick,
) {
    val c = SongPadTheme.colors
    Row(
        modifier = modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Surface(
            onClick = onClick,
            shape = CircleShape,
            color = c.accent2,
            contentColor = c.bg,
            modifier = Modifier.size(32.dp),
        ) {
            Box(contentAlignment = Alignment.Center) {
                Icon(
                    imageVector = SongPadIcons.Lyrics,
                    contentDescription = "Open $name",
                    modifier = Modifier.size(15.dp),
                )
            }
        }
        Column(
            modifier = Modifier
                .weight(1f)
                .clip(RoundedCornerShape(Radii.sm))
                .combinedClickable(
                    onClick = onClick,
                    onLongClick = onLongClick ?: onMoreClick,
                )
                .padding(vertical = 2.dp),
        ) {
            Text(
                name,
                style = MaterialTheme.typography.titleSmall.copy(
                    fontFamily = SongPadFonts.heading,
                    fontWeight = FontWeight.Normal,
                    fontSize = 15.sp,
                ),
                color = c.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                metaLine,
                style = MaterialTheme.typography.bodySmall.copy(fontSize = 11.sp),
                color = c.text.copy(alpha = 0.60f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        TonalAddToSongPill(onClick = onAssignToSong)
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
                        contentDescription = "Options for $name",
                        tint = c.text.copy(alpha = 0.65f),
                        modifier = Modifier.size(18.dp),
                    )
                }
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun TakeListItem(
    name: String,
    typeLabel: String,
    typeIcon: ImageVector,
    durationLabel: String,
    metaLine: String,
    statusBadge: String?,
    isPlaying: Boolean,
    onClick: () -> Unit,
    onPlay: () -> Unit,
    modifier: Modifier = Modifier,
    onLongClick: (() -> Unit)? = null,
    selectionMode: Boolean = false,
    selected: Boolean = false,
    trailing: (@Composable () -> Unit)? = null,
) {
    val c = SongPadTheme.colors
    val cardBg = when {
        selectionMode && selected -> c.accent100
        !selectionMode && isPlaying -> c.accent100
        else -> c.surface
    }
    val border = when {
        selectionMode && selected -> BorderStroke(1.5.dp, c.accent)
        selectionMode -> BorderStroke(1.dp, c.divider)
        else -> null
    }
    val typeTone = when {
        typeLabel.contains("Voice") && typeLabel.contains("Piano") -> TagTone.Outline
        typeLabel.contains("Piano") -> TagTone.Accent2
        else -> TagTone.Accent
    }
    val shape = RoundedCornerShape(Radii.card)
    Surface(
        shape = shape,
        color = cardBg,
        contentColor = c.text,
        border = border,
        modifier = modifier
            .fillMaxWidth()
            .clip(shape)
            .combinedClickable(
                onClick = onClick,
                onLongClick = if (selectionMode) null else onLongClick,
            ),
    ) {
        Row(
            Modifier
                .defaultMinSize(minHeight = 60.dp)
                .padding(horizontal = 15.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(11.dp),
        ) {
            if (selectionMode) {
                SelectionCircleIndicator(
                    selected = selected,
                    contentDescription = if (selected) "Selected $name" else "Select $name",
                    size = 34.dp,
                )
            } else {
                Surface(
                    onClick = onPlay,
                    shape = CircleShape,
                    color = c.accent,
                    contentColor = c.bg,
                    modifier = Modifier.size(34.dp),
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Icon(
                            icon = if (isPlaying) SongPadIcons.Pause else Icons.Default.PlayArrow,
                            contentDescription = if (isPlaying) "Pause" else "Play $name",
                            modifier = Modifier.size(16.dp),
                        )
                    }
                }
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    name,
                    style = MaterialTheme.typography.titleSmall.copy(fontSize = 14.sp, fontWeight = FontWeight.Medium),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Row(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        "$durationLabel · $metaLine",
                        style = MaterialTheme.typography.bodySmall.copy(fontSize = 11.5.sp),
                        color = c.text.copy(alpha = 0.60f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (statusBadge != null) TagChip(statusBadge, tone = TagTone.Warning)
                }
            }
            TagChip(typeLabel, tone = typeTone)
            if (!selectionMode) {
                trailing?.invoke()
            }
        }
    }
}

@Composable
private fun SelectionCircleIndicator(
    selected: Boolean,
    contentDescription: String,
    size: androidx.compose.ui.unit.Dp,
) {
    val c = SongPadTheme.colors
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(size)
            .clip(CircleShape)
            .background(if (selected) c.accent else Color.Transparent)
            .border(
                width = if (selected) 0.dp else 1.5.dp,
                color = if (selected) Color.Transparent else c.textTertiary,
                shape = CircleShape,
            ),
    ) {
        if (selected) {
            androidx.compose.material3.Icon(
                imageVector = SongPadIcons.Check,
                contentDescription = contentDescription,
                tint = c.onAccent,
                modifier = Modifier.size(size * 0.54f),
            )
        }
    }
}

@Composable
private fun Icon(icon: ImageVector, contentDescription: String?, modifier: Modifier = Modifier) {
    androidx.compose.material3.Icon(imageVector = icon, contentDescription = contentDescription, modifier = modifier)
}

/** Calm tonal pill action used inside Unfiled cards so the accent remains reserved for primary CTAs. */
@Composable
private fun TonalAddToSongPill(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = SongPadTheme.colors
    Surface(
        onClick = onClick,
        shape = RoundedCornerShape(Radii.pill),
        color = if (c.isDark) c.surface.copy(alpha = 0.72f) else c.surface.copy(alpha = 0.88f),
        contentColor = c.text,
        modifier = modifier.defaultMinSize(minHeight = 32.dp),
    ) {
        Text(
            text = "Add to a song",
            style = MaterialTheme.typography.labelMedium.copy(
                fontSize = 11.5.sp,
                fontWeight = FontWeight.SemiBold,
            ),
            maxLines = 1,
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
        )
    }
}

/** Grouped card container for Settings sections: borderless elevated surface with generous 20dp horizontal inset. */
@Composable
fun SettingsGroupCard(
    modifier: Modifier = Modifier,
    kicker: String? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val c = SongPadTheme.colors
    Surface(
        shape = RoundedCornerShape(22.dp),
        color = c.surface,
        contentColor = c.text,
        shadowElevation = if (c.isDark) 0.dp else 1.5.dp,
        modifier = modifier.fillMaxWidth().padding(horizontal = 20.dp),
    ) {
        Column(
            modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
        ) {
            if (!kicker.isNullOrBlank()) {
                Text(
                    kicker,
                    style = MaterialTheme.typography.labelMedium.copy(
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                    ),
                    color = c.textSecondary,
                    modifier = Modifier.padding(top = 8.dp, bottom = 4.dp),
                )
            }
            content()
        }
    }
}

/** A row inside a Settings card or detail sheet: crisp outline icon, single-line title, inline value, chevron, or custom trailing. */
@Composable
fun SettingRow(
    title: String,
    subtitle: String? = null,
    onClick: (() -> Unit)?,
    modifier: Modifier = Modifier,
    showTopDivider: Boolean = false,
    leadingIcon: ImageVector? = null,
    trailingValue: String? = null,
    showChevron: Boolean = false,
    trailing: (@Composable () -> Unit)? = null,
) {
    val c = SongPadTheme.colors
    Column(modifier = modifier.fillMaxWidth()) {
        if (showTopDivider) {
            HorizontalDivider(
                color = c.divider.copy(alpha = 0.55f),
                thickness = 0.5.dp,
                modifier = Modifier.padding(start = if (leadingIcon != null) 34.dp else 0.dp),
            )
        }
        Surface(
            onClick = onClick ?: {},
            enabled = onClick != null,
            color = Color.Transparent,
            contentColor = c.text,
            shape = RoundedCornerShape(Radii.md),
            modifier = Modifier.fillMaxWidth(),
        ) {
            Row(
                Modifier
                    .defaultMinSize(minHeight = 50.dp)
                    .padding(vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                if (leadingIcon != null) {
                    androidx.compose.material3.Icon(
                        leadingIcon,
                        contentDescription = null,
                        tint = c.textSecondary,
                        modifier = Modifier.size(20.dp),
                    )
                }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(
                        title,
                        style = MaterialTheme.typography.bodyMedium.copy(
                            fontSize = 14.5.sp,
                            fontWeight = FontWeight.Medium,
                        ),
                        color = c.text,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (!subtitle.isNullOrBlank()) {
                        Text(
                            subtitle,
                            style = MaterialTheme.typography.bodySmall.copy(fontSize = 12.sp),
                            color = c.textSecondary,
                        )
                    }
                }
                if (trailingValue != null) {
                    Text(
                        trailingValue,
                        style = MaterialTheme.typography.bodySmall.copy(fontSize = 13.5.sp),
                        color = c.textSecondary,
                        maxLines = 1,
                    )
                }
                trailing?.invoke()
                if (showChevron) {
                    androidx.compose.material3.Icon(
                        imageVector = Icons.AutoMirrored.Outlined.KeyboardArrowRight,
                        contentDescription = null,
                        tint = c.textTertiary,
                        modifier = Modifier.size(18.dp),
                    )
                }
            }
        }
    }
}
