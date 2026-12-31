package com.songpad.app.navigation

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Archive
import androidx.compose.material.icons.outlined.FileOpen
import androidx.compose.material.icons.outlined.ImportExport
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupProperties
import com.songpad.core.ui.icons.SongPadIcons
import com.songpad.core.ui.theme.Dimens
import com.songpad.core.ui.theme.Radii
import com.songpad.core.ui.theme.SongPadTheme
import com.songpad.core.ui.theme.ThemeVariant

private val DockCircleSize = 52.dp
private val RecordPillHeight = 52.dp

/**
 * Floating home dock:
 * `( Lyrics )   ( Piano )   ( ⇅ )   [ (Mic) Record ]`
 *
 * Individual borderless circular icon buttons with soft drop shadows are spaced evenly beside
 * the distinct primary-accent "Record" pill on the right. A soft bottom-to-top background
 * gradient fade sits behind the dock so scrolled content glides visibly underneath.
 */
@Composable
fun SongPadBottomBar(
    onLyrics: () -> Unit,
    onPiano: () -> Unit,
    onRecord: () -> Unit,
    modifier: Modifier = Modifier,
    onImportFile: () -> Unit = {},
    onExportBackup: () -> Unit = {},
    onShareTakes: () -> Unit = {},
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
            DockCircleButton(
                icon = SongPadIcons.Lyrics,
                contentDescription = "Record with Lyrics",
                onClick = onLyrics,
                modifier = Modifier.testTag("dock_lyrics_button"),
            )
            DockCircleButton(
                icon = SongPadIcons.Piano,
                contentDescription = "Record with Piano",
                onClick = onPiano,
                modifier = Modifier.testTag("dock_piano_button"),
            )
            Box {
                DockCircleButton(
                    icon = Icons.Outlined.ImportExport,
                    contentDescription = "Import or export",
                    active = showTransferMenu,
                    onClick = { showTransferMenu = !showTransferMenu },
                    modifier = Modifier.testTag("dock_transfer_button"),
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
                        TransferPopoverMenu(
                            onImportFile = {
                                showTransferMenu = false
                                onImportFile()
                            },
                            onExportBackup = {
                                showTransferMenu = false
                                onExportBackup()
                            },
                            onShareTakes = {
                                showTransferMenu = false
                                onShareTakes()
                            },
                        )
                    }
                }
            }

            // Primary record-colored floating Record pill (matches RecordButton across all themes)
            Surface(
                onClick = onRecord,
                shape = RoundedCornerShape(Radii.pill),
                color = c.record,
                contentColor = c.onAccent,
                shadowElevation = 8.dp,
                modifier = Modifier
                    .height(RecordPillHeight)
                    .sizeIn(minWidth = Dimens.minTouchTarget, minHeight = Dimens.minTouchTarget)
                    .testTag("dock_record_button")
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
fun SongPadActionRail(
    onLyrics: () -> Unit,
    onPiano: () -> Unit,
    onRecord: () -> Unit,
    modifier: Modifier = Modifier,
    onImportFile: () -> Unit = {},
    onExportBackup: () -> Unit = {},
    onShareTakes: () -> Unit = {},
) {
    val c = SongPadTheme.colors
    var showTransferMenu by remember { mutableStateOf(false) }

    // Floating vertical glass pill encasing the 4 capture/transfer actions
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
                RailPillIconButton(
                    icon = SongPadIcons.Lyrics,
                    contentDescription = "Record with Lyrics",
                    onClick = onLyrics,
                    modifier = Modifier.testTag("dock_lyrics_button"),
                )
                RailPillIconButton(
                    icon = SongPadIcons.Piano,
                    contentDescription = "Record with Piano",
                    onClick = onPiano,
                    modifier = Modifier.testTag("dock_piano_button"),
                )
                Box {
                    RailPillIconButton(
                        icon = Icons.Outlined.ImportExport,
                        contentDescription = "Import or export",
                        active = showTransferMenu,
                        onClick = { showTransferMenu = !showTransferMenu },
                        modifier = Modifier.testTag("dock_transfer_button"),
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
                            TransferPopoverMenu(
                                onImportFile = {
                                    showTransferMenu = false
                                    onImportFile()
                                },
                                onExportBackup = {
                                    showTransferMenu = false
                                    onExportBackup()
                                },
                                onShareTakes = {
                                    showTransferMenu = false
                                    onShareTakes()
                                },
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

                // Primary record-colored circular Record button (largest inside the pill)
                Surface(
                    onClick = onRecord,
                    shape = CircleShape,
                    color = c.record,
                    contentColor = c.onAccent,
                    shadowElevation = 4.dp,
                    modifier = Modifier
                        .size(48.dp)
                        .testTag("dock_record_button")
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
private fun RailPillIconButton(
    icon: ImageVector,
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
private fun DockCircleButton(
    icon: ImageVector,
    contentDescription: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    active: Boolean = false,
    size: androidx.compose.ui.unit.Dp = DockCircleSize,
    iconSize: androidx.compose.ui.unit.Dp = 21.dp,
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

@Composable
private fun TransferPopoverMenu(
    onImportFile: () -> Unit,
    onExportBackup: () -> Unit,
    onShareTakes: () -> Unit,
) {
    val c = SongPadTheme.colors
    Surface(
        shape = RoundedCornerShape(20.dp),
        color = c.surface,
        contentColor = c.text,
        shadowElevation = if (c.isDark) 6.dp else 10.dp,
        modifier = Modifier
            .width(196.dp)
            .testTag("dock_transfer_menu"),
    ) {
        Column(modifier = Modifier.padding(vertical = 6.dp)) {
            PopoverMenuItem(
                icon = Icons.Outlined.FileOpen,
                label = "Import file",
                onClick = onImportFile,
                modifier = Modifier.testTag("transfer_import_file"),
            )
            HorizontalDivider(
                color = c.divider.copy(alpha = 0.5f),
                thickness = 0.5.dp,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
            PopoverMenuItem(
                icon = Icons.Outlined.Archive,
                label = "Export backup",
                onClick = onExportBackup,
                modifier = Modifier.testTag("transfer_export_backup"),
            )
            HorizontalDivider(
                color = c.divider.copy(alpha = 0.5f),
                thickness = 0.5.dp,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
            PopoverMenuItem(
                icon = Icons.Outlined.Share,
                label = "Share takes",
                onClick = onShareTakes,
                modifier = Modifier.testTag("transfer_share_takes"),
            )
        }
    }
}

@Composable
private fun PopoverMenuItem(
    icon: ImageVector,
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = SongPadTheme.colors
    Row(
        modifier = modifier
            .fillMaxWidth()
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 13.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            tint = c.textSecondary,
            modifier = Modifier.size(19.dp),
        )
        Text(
            text = label,
            style = MaterialTheme.typography.bodyMedium.copy(
                fontSize = 14.sp,
                fontWeight = FontWeight.Medium,
            ),
            color = c.text,
            maxLines = 1,
        )
    }
}

@Preview(name = "Dock — SongPad Light", showBackground = true)
@Composable
private fun SongPadBottomBarLightPreview() = SongPadTheme(variant = ThemeVariant.SONGPAD_LIGHT) {
    Box(Modifier.fillMaxWidth().height(120.dp).background(SongPadTheme.colors.bg), contentAlignment = Alignment.BottomCenter) {
        SongPadBottomBar(onLyrics = {}, onPiano = {}, onRecord = {})
    }
}

@Preview(name = "Dock — SongPad Dark", showBackground = true)
@Composable
private fun SongPadBottomBarDarkPreview() = SongPadTheme(variant = ThemeVariant.SONGPAD_DARK, darkTheme = true) {
    Box(Modifier.fillMaxWidth().height(120.dp).background(SongPadTheme.colors.bg), contentAlignment = Alignment.BottomCenter) {
        SongPadBottomBar(onLyrics = {}, onPiano = {}, onRecord = {})
    }
}

@Preview(name = "Dock — Melody Light", showBackground = true)
@Composable
private fun SongPadBottomBarMelodyLightPreview() = SongPadTheme(variant = ThemeVariant.MELODY_LIGHT) {
    Box(Modifier.fillMaxWidth().height(120.dp).background(SongPadTheme.colors.bg), contentAlignment = Alignment.BottomCenter) {
        SongPadBottomBar(onLyrics = {}, onPiano = {}, onRecord = {})
    }
}

@Preview(name = "Dock — Melody Dark", showBackground = true)
@Composable
private fun SongPadBottomBarMelodyDarkPreview() = SongPadTheme(variant = ThemeVariant.MELODY_DARK, darkTheme = true) {
    Box(Modifier.fillMaxWidth().height(120.dp).background(SongPadTheme.colors.bg), contentAlignment = Alignment.BottomCenter) {
        SongPadBottomBar(onLyrics = {}, onPiano = {}, onRecord = {})
    }
}
