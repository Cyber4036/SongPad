package com.songpad.core.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Description
import androidx.compose.material.icons.outlined.Folder
import androidx.compose.material.icons.outlined.GraphicEq
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.songpad.core.ui.theme.Radii
import com.songpad.core.ui.theme.SongPadFonts
import com.songpad.core.ui.theme.SongPadTheme
import com.songpad.core.ui.theme.Spacing

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SongPadBottomSheet(
    onDismiss: () -> Unit,
    title: String? = null,
    subtitle: String? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val c = SongPadTheme.colors
    val state = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = state,
        containerColor = c.bg,
        contentColor = c.text,
        shape = RoundedCornerShape(topStart = Radii.sheet, topEnd = Radii.sheet),
        dragHandle = {
            Box(
                Modifier
                    .padding(top = 12.dp, bottom = 10.dp)
                    .width(42.dp)
                    .height(4.dp)
                    .background(c.divider, RoundedCornerShape(Radii.pill)),
            )
        },
    ) {
        Column(
            Modifier
                .fillMaxWidth()
                .imePadding()
                .verticalScroll(rememberScrollState())
                .padding(start = Spacing.screen, end = Spacing.screen, bottom = 26.dp),
            verticalArrangement = Arrangement.spacedBy(7.dp),
        ) {
            if (title != null) {
                Text(
                    title,
                    style = MaterialTheme.typography.headlineSmall.copy(
                        fontFamily = SongPadFonts.heading,
                        fontSize = 19.sp,
                    ),
                    color = c.text,
                )
            }
            if (subtitle != null) {
                Text(
                    subtitle,
                    style = MaterialTheme.typography.bodySmall.copy(fontSize = 12.5.sp),
                    color = c.text.copy(alpha = 0.60f),
                    modifier = Modifier.padding(bottom = 6.dp),
                )
            } else if (title != null) {
                Spacer(Modifier.height(4.dp))
            }
            content()
        }
    }
}

/**
 * Grouped card container for bottom sheet options, matching [SettingsGroupCard].
 * Place related [SheetOptionRow] items inside with `grouped = true` and `showTopDivider = true`
 * on rows after the first.
 */
@Composable
fun SheetOptionGroup(
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit,
) {
    val c = SongPadTheme.colors
    Surface(
        shape = RoundedCornerShape(22.dp),
        color = c.surface,
        contentColor = c.text,
        shadowElevation = if (c.isDark) 0.dp else 1.5.dp,
        modifier = modifier.fillMaxWidth(),
    ) {
        Column(
            modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp),
            content = content,
        )
    }
}

/**
 * Option row inside a [SongPadBottomSheet].
 *
 * When [grouped] is `true`, the row sits transparently inside a [SheetOptionGroup] container with
 * an optional top hairline divider. When `false`, it renders as its own standalone rounded card
 * container (useful for isolated or single-action groups like Delete).
 */
@Composable
fun SheetOptionRow(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    leadingIcon: ImageVector? = null,
    meta: String? = null,
    destructive: Boolean = false,
    accent: Boolean = false,
    grouped: Boolean = false,
    showTopDivider: Boolean = false,
    trailing: (@Composable () -> Unit)? = null,
) {
    val c = SongPadTheme.colors
    val bg = when {
        grouped -> Color.Transparent
        destructive -> c.surface
        accent -> c.accent100
        else -> c.surface
    }
    val fg = when {
        destructive -> c.destructive
        accent -> if (grouped) c.accent else c.accent800
        else -> c.text
    }
    val iconTint = when {
        destructive -> c.destructive
        accent -> if (grouped) c.accent else c.accent800
        else -> c.textSecondary
    }
    val rowContent: @Composable () -> Unit = {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(
                    horizontal = if (grouped) 0.dp else 16.dp,
                    vertical = 13.dp,
                ),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            if (leadingIcon != null) {
                Icon(
                    imageVector = leadingIcon,
                    contentDescription = null,
                    tint = iconTint,
                    modifier = Modifier.size(20.dp),
                )
            }
            Text(
                label,
                style = MaterialTheme.typography.bodyMedium.copy(
                    fontSize = 14.5.sp,
                    fontWeight = if (destructive || accent) FontWeight.SemiBold else FontWeight.Medium,
                ),
                color = fg,
                modifier = Modifier.weight(1f),
            )
            if (!meta.isNullOrBlank()) {
                Text(
                    meta,
                    style = MaterialTheme.typography.bodySmall.copy(fontSize = 12.sp),
                    color = if (destructive) c.destructive.copy(alpha = 0.72f) else c.textSecondary,
                )
            }
            trailing?.invoke()
        }
    }

    if (grouped) {
        Column(modifier = modifier.fillMaxWidth()) {
            if (showTopDivider) {
                HorizontalDivider(
                    color = c.divider.copy(alpha = 0.55f),
                    thickness = 0.5.dp,
                    modifier = Modifier.padding(start = if (leadingIcon != null) 34.dp else 0.dp),
                )
            }
            Surface(
                onClick = onClick,
                shape = RoundedCornerShape(Radii.md),
                color = Color.Transparent,
                contentColor = fg,
                modifier = Modifier.fillMaxWidth(),
            ) {
                rowContent()
            }
        }
    } else {
        Surface(
            onClick = onClick,
            shape = RoundedCornerShape(22.dp),
            color = bg,
            contentColor = fg,
            shadowElevation = if (c.isDark) 0.dp else 1.5.dp,
            modifier = modifier.fillMaxWidth(),
        ) {
            rowContent()
        }
    }
}

/** Destructive actions require confirmation with clear wording (Phase 0 §21). */
@Composable
fun ConfirmDialog(
    title: String,
    body: String,
    confirmLabel: String,
    onConfirm: () -> Unit,
    onDismiss: () -> Unit,
    destructive: Boolean = true,
) {
    val c = SongPadTheme.colors
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = c.surface,
        titleContentColor = c.text,
        textContentColor = c.text.copy(alpha = 0.85f),
        shape = RoundedCornerShape(Radii.sheet),
        title = {
            Text(
                title,
                style = MaterialTheme.typography.headlineSmall.copy(
                    fontFamily = SongPadFonts.heading,
                    fontSize = 20.sp,
                ),
            )
        },
        text = { Text(body, style = MaterialTheme.typography.bodyMedium.copy(fontSize = 14.sp)) },
        confirmButton = {
            PrimaryButton(
                text = confirmLabel,
                onClick = onConfirm,
                compact = true,
            )
        },
        dismissButton = {
            SecondaryButton(
                text = "Cancel",
                onClick = onDismiss,
                compact = true,
            )
        },
    )
}

/** Lightweight single-field dialog: name a Song, rename a Take (Phase 0 §14 "no multi-step wizard"). */
@Composable
fun TextInputDialog(
    title: String,
    label: String,
    initialValue: String,
    confirmLabel: String,
    onConfirm: (String) -> Unit,
    onDismiss: () -> Unit,
    validate: (String) -> String? = { if (it.isBlank()) "Enter a name" else null },
) {
    val c = SongPadTheme.colors
    var value by rememberSaveable { mutableStateOf(initialValue) }
    val error = validate(value)
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = c.surface,
        titleContentColor = c.text,
        shape = RoundedCornerShape(Radii.sheet),
        title = {
            Text(
                title,
                style = MaterialTheme.typography.headlineSmall.copy(
                    fontFamily = SongPadFonts.heading,
                    fontSize = 20.sp,
                ),
            )
        },
        text = {
            OutlinedTextField(
                value = value,
                onValueChange = { value = it },
                placeholder = { Text(label) },
                singleLine = true,
                shape = RoundedCornerShape(Radii.pill),
                isError = error != null && value.isNotEmpty(),
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                colors = OutlinedTextFieldDefaults.colors(
                    focusedBorderColor = c.accent,
                    unfocusedBorderColor = c.divider,
                    cursorColor = c.accent,
                    focusedLabelColor = c.accent,
                    focusedContainerColor = c.bg,
                    unfocusedContainerColor = c.bg,
                ),
                modifier = Modifier.fillMaxWidth(),
            )
        },
        confirmButton = {
            PrimaryButton(
                text = confirmLabel,
                onClick = { if (error == null) onConfirm(value.trim()) },
                enabled = error == null,
                compact = true,
            )
        },
        dismissButton = {
            SecondaryButton(
                text = "Cancel",
                onClick = onDismiss,
                compact = true,
            )
        },
    )
}

/**
 * Reusable bottom sheet for importing SongPad bundles (`.zip`, `.songpad`, `.bin`), standalone audio recordings
 * (`.m4a`, `.flac`, `.wav`, `.mp3`), and plain-text lyrics (`.txt`).
 */
@Composable
fun ImportBottomSheet(
    onDismiss: () -> Unit,
    onPickBundleOrAny: () -> Unit,
    onPickAudio: () -> Unit,
    onPickLyrics: () -> Unit,
    title: String = "Import into SongPad",
    subtitle: String = "Restore an exported song bundle (.zip or .songpad), or bring in audio recordings and .txt lyrics.",
    allowBundle: Boolean = true,
    isBusy: Boolean = false,
    statusTitle: String? = null,
    statusBody: String? = null,
    isError: Boolean = false,
    primaryActionLabel: String? = null,
    onPrimaryAction: (() -> Unit)? = null,
) {
    val c = SongPadTheme.colors
    SongPadBottomSheet(
        onDismiss = onDismiss,
        title = title,
        subtitle = subtitle,
    ) {
        if (isBusy) {
            Surface(
                shape = RoundedCornerShape(Radii.card),
                color = c.surface,
                border = BorderStroke(1.dp, c.divider),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        text = statusTitle ?: "Importing…",
                        style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.SemiBold),
                        color = c.text,
                    )
                    Text(
                        text = statusBody ?: "Reading files, restoring sections, and building waveform peaks…",
                        style = MaterialTheme.typography.bodySmall,
                        color = c.textSecondary,
                    )
                }
            }
        } else if (statusTitle != null) {
            Surface(
                shape = RoundedCornerShape(Radii.card),
                color = if (isError) c.accent100 else c.surface,
                border = BorderStroke(1.dp, if (isError) c.accent else c.divider),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(
                        text = statusTitle,
                        style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.SemiBold),
                        color = if (isError) c.accent800 else c.success,
                    )
                    if (!statusBody.isNullOrBlank()) {
                        Text(
                            text = statusBody,
                            style = MaterialTheme.typography.bodySmall,
                            color = if (isError) c.accent800 else c.textSecondary,
                        )
                    }
                }
            }
            if (primaryActionLabel != null && onPrimaryAction != null) {
                Spacer(Modifier.height(4.dp))
                PrimaryButton(
                    text = primaryActionLabel,
                    onClick = onPrimaryAction,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        }

        if (!isBusy) {
            SheetOptionGroup {
                if (allowBundle) {
                    SheetOptionRow(
                        label = "Song bundle (.zip, .songpad, .bin)",
                        leadingIcon = Icons.Outlined.Folder,
                        meta = "All content",
                        accent = true,
                        grouped = true,
                        onClick = onPickBundleOrAny,
                    )
                }
                SheetOptionRow(
                    label = "Audio recording (.mp3, .wav, .m4a)",
                    leadingIcon = Icons.Outlined.GraphicEq,
                    meta = "Take",
                    accent = !allowBundle,
                    grouped = true,
                    showTopDivider = allowBundle,
                    onClick = onPickAudio,
                )
                SheetOptionRow(
                    label = "Lyrics text file (.txt)",
                    leadingIcon = Icons.Outlined.Description,
                    meta = "Sections",
                    grouped = true,
                    showTopDivider = true,
                    onClick = onPickLyrics,
                )
            }
        }
    }
}
