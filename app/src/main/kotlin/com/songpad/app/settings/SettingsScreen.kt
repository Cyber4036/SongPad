package com.songpad.app.settings

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import com.songpad.core.ui.theme.rememberIsCompactLandscape
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Description
import androidx.compose.material.icons.outlined.FileOpen
import androidx.compose.material.icons.outlined.Folder
import androidx.compose.material.icons.outlined.GraphicEq
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.Mic
import androidx.compose.material.icons.outlined.Notifications
import androidx.compose.material.icons.outlined.NotificationsActive
import androidx.compose.material.icons.outlined.Palette
import androidx.compose.material.icons.outlined.Storage
import androidx.compose.material.icons.outlined.UnfoldMore
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.songpad.app.BuildConfig
import com.songpad.core.model.take.QualityMode
import com.songpad.core.ui.components.ImportBottomSheet
import com.songpad.core.ui.components.SettingRow
import com.songpad.core.ui.components.SettingsGroupCard
import com.songpad.core.ui.components.SongPadBottomSheet
import com.songpad.core.ui.components.SongPadBrandTile
import com.songpad.core.ui.components.SongPadTopBar
import com.songpad.core.ui.components.TagChip
import com.songpad.core.ui.components.TagTone
import com.songpad.core.ui.theme.SongPadFonts
import com.songpad.core.ui.theme.SongPadTheme
import com.songpad.core.ui.theme.Spacing
import com.songpad.core.ui.theme.ThemeMode
import com.songpad.core.ui.theme.ThemePreference
import com.songpad.core.ui.theme.ThemeVariant

@Composable
fun SettingsScreen(
    onBack: () -> Unit,
    onOpenNudges: () -> Unit,
    onOpenSong: (String) -> Unit = {},
    onOpenUnifiedImport: (() -> Unit)? = null,
    viewModel: SettingsViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val showLicenses by viewModel.showLicenses.collectAsStateWithLifecycle()
    val importSheet by viewModel.importSheet.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val sysDark = isSystemInDarkTheme()
    val micGranted = ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
    val notifGranted = Build.VERSION.SDK_INT < 33 || ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
    val openAppSettings = {
        context.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    val importPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
        if (uri != null) {
            val name = runCatching {
                context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                    if (cursor.moveToFirst()) cursor.getString(0) else null
                }
            }.getOrNull() ?: uri.lastPathSegment ?: "imported_file"
            val mime = context.contentResolver.getType(uri)
            viewModel.importFile(name, mime) { context.contentResolver.openInputStream(uri) }
        }
    }

    SettingsContent(
        state = state,
        sysDark = sysDark,
        micGranted = micGranted,
        notifGranted = notifGranted,
        onBack = onBack,
        onSetThemeVariant = viewModel::setThemeVariant,
        onOpenAppSettings = openAppSettings,
        onSetQualityMode = viewModel::setQualityMode,
        onRefreshStorage = viewModel::refreshStorage,
        onSetNudgesEnabled = viewModel::setNudgesEnabled,
        onOpenReminders = onOpenNudges,
        onOpenImportSheet = { onOpenUnifiedImport?.invoke() ?: viewModel.openImportSheet() },
        onOpenLicenses = { viewModel.setShowLicenses(true) },
    )

    if (showLicenses) {
        SongPadBottomSheet(onDismiss = { viewModel.setShowLicenses(false) }, title = "Open source licenses") {
            Text(
                LICENSES,
                Modifier.padding(vertical = 8.dp),
                style = MaterialTheme.typography.bodySmall,
                color = SongPadTheme.colors.textSecondary,
            )
        }
    }

    importSheet?.let { sh ->
        ImportBottomSheet(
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
                    viewModel.closeImportSheet()
                    onOpenSong(id)
                }
            } else null,
            onDismiss = viewModel::closeImportSheet,
        )
    }
}

@Composable
internal fun SettingsContent(
    state: SettingsUiState,
    sysDark: Boolean,
    micGranted: Boolean,
    notifGranted: Boolean,
    onBack: () -> Unit,
    onSetThemeVariant: (String?) -> Unit,
    onOpenAppSettings: () -> Unit,
    onSetQualityMode: (QualityMode) -> Unit,
    onRefreshStorage: () -> Unit,
    onSetNudgesEnabled: (Boolean) -> Unit,
    onOpenReminders: () -> Unit,
    onOpenImportSheet: () -> Unit,
    onOpenLicenses: () -> Unit,
) {
    val c = SongPadTheme.colors
    val isCompactLandscape = rememberIsCompactLandscape()
    val themePref = ThemePreference.fromStorageValue(state.themeVariant)
    val isMelodyFamily = themePref.personality == ThemeVariant.Personality.MELODY_STUDIO
    val modeLabel = themePref.mode.displayName
    val familyLabel = if (isMelodyFamily) "Melody Studio" else "SongPad"
    var themeMenuExpanded by remember { mutableStateOf(false) }

    fun toggleFamily() {
        val nextPersonality = if (isMelodyFamily) {
            ThemeVariant.Personality.SONGPAD
        } else {
            ThemeVariant.Personality.MELODY_STUDIO
        }
        onSetThemeVariant(themePref.copy(personality = nextPersonality).toStorageValue())
    }

    val switchColors = SwitchDefaults.colors(
        checkedThumbColor = c.onAccent,
        checkedTrackColor = c.accent,
        uncheckedThumbColor = c.surface,
        uncheckedTrackColor = c.divider.copy(alpha = 0.8f),
        uncheckedBorderColor = Color.Transparent,
    )

    Column(Modifier.fillMaxSize().background(c.bg)) {
        SongPadTopBar(
            title = "Settings",
            onBack = onBack,
            centeredTitle = true,
        )

        Box(
            modifier = Modifier.fillMaxSize(),
            contentAlignment = Alignment.TopCenter,
        ) {
        Column(
            modifier = Modifier
                .then(if (isCompactLandscape) Modifier.widthIn(max = 640.dp) else Modifier)
                .fillMaxSize()
                .verticalScroll(rememberScrollState()),
        ) {
            SettingsSectionLabel("Appearance")
            SettingsGroupCard {
                SettingRow(
                    title = "Style",
                    leadingIcon = Icons.Outlined.Palette,
                    onClick = { toggleFamily() },
                    trailingValue = familyLabel,
                    trailing = {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            val swatches = if (isMelodyFamily) {
                                listOf(Color(0xFF5B7FFF), Color(0xFF3ECFA0))
                            } else {
                                listOf(Color(0xFFE05A47), Color(0xFFE8A838))
                            }
                            swatches.forEach { swatch ->
                                Box(
                                    modifier = Modifier
                                        .size(10.dp)
                                        .clip(CircleShape)
                                        .background(swatch),
                                )
                            }
                            Icon(
                                imageVector = Icons.Outlined.UnfoldMore,
                                contentDescription = null,
                                tint = c.textTertiary,
                                modifier = Modifier.size(16.dp),
                            )
                        }
                    },
                )
                SettingRow(
                    title = "Theme",
                    leadingIcon = Icons.Outlined.Info,
                    showTopDivider = true,
                    onClick = { themeMenuExpanded = true },
                    trailingValue = modeLabel,
                    trailing = {
                        Box {
                            Icon(
                                imageVector = Icons.Outlined.UnfoldMore,
                                contentDescription = null,
                                tint = c.textTertiary,
                                modifier = Modifier.size(16.dp),
                            )
                            DropdownMenu(
                                expanded = themeMenuExpanded,
                                onDismissRequest = { themeMenuExpanded = false },
                                containerColor = c.surface,
                                shape = RoundedCornerShape(16.dp),
                                shadowElevation = 6.dp,
                            ) {
                                listOf(ThemeMode.SYSTEM, ThemeMode.DARK, ThemeMode.LIGHT).forEach { mode ->
                                    val selected = mode == themePref.mode
                                    DropdownMenuItem(
                                        text = {
                                            Text(
                                                text = mode.displayName,
                                                style = MaterialTheme.typography.bodyMedium.copy(
                                                    fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                                ),
                                                color = if (selected) c.accent else c.text,
                                            )
                                        },
                                        trailingIcon = if (selected) {
                                            {
                                                Icon(
                                                    imageVector = Icons.Rounded.Check,
                                                    contentDescription = null,
                                                    tint = c.accent,
                                                    modifier = Modifier.size(16.dp),
                                                )
                                            }
                                        } else null,
                                        onClick = {
                                            themeMenuExpanded = false
                                            onSetThemeVariant(themePref.copy(mode = mode).toStorageValue())
                                        },
                                    )
                                }
                            }
                        }
                    },
                )
            }
            SettingsHelperCaption(
                if (isMelodyFamily) {
                    "Cool slate and electric indigo across light and dark modes."
                } else {
                    "Warm paper and terracotta across light and dark modes."
                },
            )

            SettingsSectionLabel("Permissions & alerts")
            SettingsGroupCard {
                SettingRow(
                    title = "Microphone",
                    leadingIcon = Icons.Outlined.Mic,
                    onClick = onOpenAppSettings,
                    trailingValue = if (micGranted) "Allowed" else "Off",
                    showChevron = true,
                )
                SettingRow(
                    title = "Notifications",
                    leadingIcon = Icons.Outlined.Notifications,
                    showTopDivider = true,
                    onClick = onOpenAppSettings,
                    trailingValue = if (notifGranted) "Allowed" else "Off",
                    showChevron = true,
                )
                SettingRow(
                    title = "Reminders",
                    leadingIcon = Icons.Outlined.NotificationsActive,
                    showTopDivider = true,
                    onClick = onOpenReminders,
                    trailing = {
                        Switch(
                            checked = state.nudgesEnabled,
                            onCheckedChange = onSetNudgesEnabled,
                            colors = switchColors,
                        )
                    },
                )
            }
            SettingsHelperCaption("Notifications fire for reminders you create or set on a song or take.")

            SettingsSectionLabel("Audio & storage")
            val lossless = state.qualityMode == QualityMode.LOSSLESS
            SettingsGroupCard {
                SettingRow(
                    title = "Lossless recording",
                    leadingIcon = Icons.Outlined.GraphicEq,
                    onClick = { onSetQualityMode(if (lossless) QualityMode.STANDARD else QualityMode.LOSSLESS) },
                    trailingValue = if (lossless) "FLAC" else "Standard",
                    trailing = {
                        Switch(
                            checked = lossless,
                            onCheckedChange = { onSetQualityMode(if (it) QualityMode.LOSSLESS else QualityMode.STANDARD) },
                            colors = switchColors,
                        )
                    },
                )
                SettingRow(
                    title = "On this device",
                    leadingIcon = Icons.Outlined.Storage,
                    showTopDivider = true,
                    onClick = onRefreshStorage,
                    trailingValue = state.storageUsedBytes.mb(),
                )
            }
            SettingsHelperCaption(
                "${state.takeDirCount} take${if (state.takeDirCount == 1) "" else "s"} stored offline on this device. Export anytime to keep a copy elsewhere.",
            )

            SettingsSectionLabel("Backup & export")
            SettingsGroupCard {
                SettingRow(
                    title = "Import projects, audio, MIDI or lyrics",
                    leadingIcon = Icons.Outlined.FileOpen,
                    onClick = onOpenImportSheet,
                    showChevron = true,
                )
                SettingRow(
                    title = "Export formats",
                    leadingIcon = Icons.Outlined.Folder,
                    showTopDivider = true,
                    onClick = null,
                    trailingValue = ".songpad · .zip · .mid · audio",
                )
            }
            SettingsHelperCaption("Per-song and per-take export stays inside each song's options sheet.")

            SettingsSectionLabel("About")
            SettingsGroupCard {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    SongPadBrandTile(
                        size = 46.dp,
                        elevation = 2.dp,
                    )
                    Column(
                        modifier = Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            Text(
                                text = "SongPad",
                                style = MaterialTheme.typography.titleMedium.copy(
                                    fontFamily = SongPadFonts.heading,
                                    fontSize = 18.sp,
                                ),
                                color = c.text,
                            )
                            TagChip(
                                text = "v${BuildConfig.VERSION_NAME}",
                                tone = TagTone.Neutral,
                            )
                        }
                        Text(
                            text = "Catch the idea before it's gone.",
                            style = MaterialTheme.typography.bodySmall.copy(fontSize = 12.5.sp),
                            color = c.textSecondary,
                        )
                    }
                }
                SettingRow(
                    title = "Open source licenses",
                    leadingIcon = Icons.Outlined.Description,
                    showTopDivider = true,
                    onClick = onOpenLicenses,
                    showChevron = true,
                )
                SettingRow(
                    title = "Privacy",
                    leadingIcon = Icons.Outlined.Lock,
                    showTopDivider = true,
                    onClick = null,
                    trailingValue = "Offline only",
                )
            }
            SettingsHelperCaption("Audio never leaves your device. No accounts, no analytics, no network.")

            Spacer(Modifier.height(Spacing.xxxl))
        }
        }
    }
}

@Composable
private fun SettingsSectionLabel(text: String) {
    Text(
        text = text,
        style = MaterialTheme.typography.labelMedium.copy(
            fontSize = 12.5.sp,
            fontWeight = FontWeight.Medium,
        ),
        color = SongPadTheme.colors.textSecondary,
        modifier = Modifier.padding(start = 36.dp, end = 20.dp, top = 22.dp, bottom = 8.dp),
    )
}

@Composable
private fun SettingsHelperCaption(text: String) {
    Text(
        text = text,
        style = MaterialTheme.typography.bodySmall.copy(
            fontSize = 12.sp,
            lineHeight = 16.5.sp,
        ),
        color = SongPadTheme.colors.textTertiary,
        modifier = Modifier.padding(start = 36.dp, end = 28.dp, top = 6.dp),
    )
}

private fun Long.mb(): String = if (this < 1024 * 1024) "${this / 1024} KB" else "%.1f MB".format(this / (1024.0 * 1024.0))

private const val LICENSES = """
Oboe — Apache License 2.0 — https://github.com/google/oboe
AndroidX Media3 — Apache License 2.0
AndroidX (Room, WorkManager, Compose, Navigation 3, Hilt) — Apache License 2.0
Kotlin and kotlinx libraries — Apache License 2.0
LAME MP3 encoder — LGPL 2.1 — linked dynamically as libsongpad_lame.so; source and build notes: docs/audio/LAME_INTEGRATION.md
Figtree — SIL Open Font License 1.1 — Erik Kennedy
Caprasimo — SIL Open Font License 1.1 — Jeremy Tribby
"""

private val PreviewSettingsState = SettingsUiState(
    qualityMode = QualityMode.STANDARD,
    themeVariant = ThemeVariant.SONGPAD_LIGHT.name,
    nudgesEnabled = true,
    storageUsedBytes = 652L * 1024L,
    takeDirCount = 4,
)

@Preview(name = "Settings — SongPad Light", showBackground = true, heightDp = 860)
@Composable
private fun SettingsSongPadLightPreview() = SongPadTheme(variant = ThemeVariant.SONGPAD_LIGHT) {
    SettingsContent(
        state = PreviewSettingsState,
        sysDark = false,
        micGranted = true,
        notifGranted = false,
        onBack = {},
        onSetThemeVariant = {},
        onOpenAppSettings = {},
        onSetQualityMode = {},
        onRefreshStorage = {},
        onSetNudgesEnabled = {},
        onOpenReminders = {},
        onOpenImportSheet = {},
        onOpenLicenses = {},
    )
}

@Preview(name = "Settings — SongPad Dark", showBackground = true, heightDp = 860)
@Composable
private fun SettingsSongPadDarkPreview() = SongPadTheme(variant = ThemeVariant.SONGPAD_DARK, darkTheme = true) {
    SettingsContent(
        state = PreviewSettingsState.copy(themeVariant = ThemeVariant.SONGPAD_DARK.name),
        sysDark = true,
        micGranted = true,
        notifGranted = true,
        onBack = {},
        onSetThemeVariant = {},
        onOpenAppSettings = {},
        onSetQualityMode = {},
        onRefreshStorage = {},
        onSetNudgesEnabled = {},
        onOpenReminders = {},
        onOpenImportSheet = {},
        onOpenLicenses = {},
    )
}

@Preview(name = "Settings — Melody Light", showBackground = true, heightDp = 860)
@Composable
private fun SettingsMelodyLightPreview() = SongPadTheme(variant = ThemeVariant.MELODY_LIGHT) {
    SettingsContent(
        state = PreviewSettingsState.copy(themeVariant = ThemeVariant.MELODY_LIGHT.name),
        sysDark = false,
        micGranted = true,
        notifGranted = false,
        onBack = {},
        onSetThemeVariant = {},
        onOpenAppSettings = {},
        onSetQualityMode = {},
        onRefreshStorage = {},
        onSetNudgesEnabled = {},
        onOpenReminders = {},
        onOpenImportSheet = {},
        onOpenLicenses = {},
    )
}

@Preview(name = "Settings — Melody Dark", showBackground = true, heightDp = 860)
@Composable
private fun SettingsMelodyDarkPreview() = SongPadTheme(variant = ThemeVariant.MELODY_DARK, darkTheme = true) {
    SettingsContent(
        state = PreviewSettingsState.copy(themeVariant = ThemeVariant.MELODY_DARK.name),
        sysDark = true,
        micGranted = true,
        notifGranted = true,
        onBack = {},
        onSetThemeVariant = {},
        onOpenAppSettings = {},
        onSetQualityMode = {},
        onRefreshStorage = {},
        onSetNudgesEnabled = {},
        onOpenReminders = {},
        onOpenImportSheet = {},
        onOpenLicenses = {},
    )
}
