package com.songpad.core.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.NotificationsActive
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.songpad.core.ui.icons.SongPadIcons
import com.songpad.core.ui.theme.Radii
import com.songpad.core.ui.theme.SongPadFonts
import com.songpad.core.ui.theme.SongPadTheme
import com.songpad.core.ui.theme.Spacing

/**
 * UI model for a due or scheduled reminder row inside [RemindersSheet].
 * Keeps `:core:ui` decoupled from domain models.
 */
data class ReminderSheetItem(
    val id: String,
    val songId: String,
    val songTitle: String,
    val dueLabel: String,
    val isDue: Boolean,
    val isRead: Boolean = false,
    val presetLabel: String? = null,
    val takeId: String? = null,
    val takeTitle: String? = null,
)

/**
 * Bottom sheet displaying due, scheduled, and standalone custom reminders,
 * opened from the Bell button in [HeaderActionCluster] or from Settings.
 */
@Composable
fun RemindersSheet(
    dueReminders: List<ReminderSheetItem>,
    scheduledReminders: List<ReminderSheetItem>,
    onDismiss: () -> Unit,
    onOpenReminder: (songId: String, takeId: String?) -> Unit,
    onClearReminder: (id: String) -> Unit,
    onMarkAllRead: (() -> Unit)? = null,
    presets: List<Pair<String, String>> = emptyList(),
    onCreateCustomReminder: ((title: String, presetName: String) -> Unit)? = null,
) {
    val c = SongPadTheme.colors
    val hasAny = dueReminders.isNotEmpty() || scheduledReminders.isNotEmpty()
    var showCreateForm by rememberSaveable { mutableStateOf(false) }
    var draftName by rememberSaveable { mutableStateOf("") }
    var selectedPresetName by rememberSaveable { mutableStateOf(presets.firstOrNull()?.first.orEmpty()) }

    SongPadBottomSheet(
        onDismiss = onDismiss,
        title = "Notifications & reminders",
        subtitle = if (hasAny) {
            "Manage your reminders or add a custom one."
        } else {
            "No reminders yet. Create a custom reminder or schedule one from any song or take."
        },
    ) {
        if (onCreateCustomReminder != null && presets.isNotEmpty()) {
            if (!showCreateForm) {
                SheetOptionRow(
                    label = "New reminder",
                    leadingIcon = Icons.Outlined.Add,
                    accent = true,
                    onClick = { showCreateForm = true },
                    modifier = Modifier.testTag("reminders_add_button"),
                )
            } else {
                SheetOptionGroup {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 12.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Text(
                            text = "New reminder",
                            style = MaterialTheme.typography.titleSmall.copy(
                                fontFamily = SongPadFonts.heading,
                                fontSize = 15.sp,
                            ),
                            color = c.text,
                        )
                        OutlinedTextField(
                            value = draftName,
                            onValueChange = { draftName = it },
                            placeholder = { Text("Reminder name (e.g. Finish bridge)") },
                            singleLine = true,
                            shape = RoundedCornerShape(Radii.md),
                            keyboardOptions = KeyboardOptions(
                                capitalization = KeyboardCapitalization.Sentences,
                                imeAction = ImeAction.Done,
                            ),
                            colors = OutlinedTextFieldDefaults.colors(
                                focusedBorderColor = c.accent,
                                unfocusedBorderColor = c.divider,
                                cursorColor = c.accent,
                                focusedContainerColor = c.bg,
                                unfocusedContainerColor = c.bg,
                            ),
                            modifier = Modifier
                                .fillMaxWidth()
                                .testTag("custom_reminder_name_input"),
                        )
                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text(
                                text = "When",
                                style = MaterialTheme.typography.labelSmall.copy(
                                    fontSize = 11.5.sp,
                                    fontWeight = FontWeight.Medium,
                                ),
                                color = c.textSecondary,
                            )
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                presets.forEach { (name, label) ->
                                    FilterPill(
                                        text = label,
                                        selected = selectedPresetName == name,
                                        onClick = { selectedPresetName = name },
                                    )
                                }
                            }
                        }
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End),
                        ) {
                            SecondaryButton(
                                text = "Cancel",
                                compact = true,
                                onClick = {
                                    showCreateForm = false
                                    draftName = ""
                                },
                            )
                            PrimaryButton(
                                text = "Save",
                                compact = true,
                                enabled = draftName.isNotBlank() && selectedPresetName.isNotBlank(),
                                onClick = {
                                    val trimmed = draftName.trim()
                                    if (trimmed.isNotEmpty() && selectedPresetName.isNotBlank()) {
                                        onCreateCustomReminder(trimmed, selectedPresetName)
                                        draftName = ""
                                        showCreateForm = false
                                    }
                                },
                            )
                        }
                    }
                }
            }
            Spacer(Modifier.height(Spacing.xs))
        }

        if (!hasAny) {
            SheetOptionGroup(
                modifier = Modifier.testTag("reminders_empty_state"),
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = 16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Box(
                        modifier = Modifier
                            .size(38.dp)
                            .background(c.surfaceVariant, CircleShape),
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(
                            imageVector = SongPadIcons.Bell,
                            contentDescription = null,
                            tint = c.textSecondary,
                            modifier = Modifier.size(18.dp),
                        )
                    }
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(
                            text = "All quiet",
                            style = MaterialTheme.typography.titleSmall.copy(
                                fontFamily = SongPadFonts.heading,
                                fontSize = 15.sp,
                            ),
                            color = c.text,
                        )
                        Text(
                            text = "Add a custom reminder above, or pick Later today, Tomorrow, or In 3 days from any song or take menu.",
                            style = MaterialTheme.typography.bodySmall.copy(fontSize = 12.5.sp),
                            color = c.textSecondary,
                        )
                    }
                }
            }
        } else {
            if (dueReminders.isNotEmpty()) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = 6.dp, top = 4.dp, bottom = 2.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = "Due",
                        style = MaterialTheme.typography.labelSmall.copy(
                            fontSize = 11.5.sp,
                            letterSpacing = 0.6.sp,
                            fontWeight = FontWeight.SemiBold,
                        ),
                        color = c.accent,
                        modifier = Modifier.weight(1f),
                    )
                    if (onMarkAllRead != null) {
                        Surface(
                            onClick = onMarkAllRead,
                            shape = RoundedCornerShape(Radii.pill),
                            color = c.accent100,
                            contentColor = c.accent800,
                        ) {
                            Text(
                                text = "Mark read",
                                style = MaterialTheme.typography.labelSmall.copy(fontSize = 11.sp, fontWeight = FontWeight.SemiBold),
                                modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
                            )
                        }
                    }
                }
                SheetOptionGroup {
                    dueReminders.forEachIndexed { index, item ->
                        ReminderRow(
                            item = item,
                            showTopDivider = index > 0,
                            onOpen = { onOpenReminder(item.songId, item.takeId) },
                            onClear = { onClearReminder(item.id) },
                        )
                    }
                }
            }

            if (scheduledReminders.isNotEmpty()) {
                Text(
                    text = "Scheduled",
                    style = MaterialTheme.typography.labelSmall.copy(
                        fontSize = 11.5.sp,
                        letterSpacing = 0.6.sp,
                        fontWeight = FontWeight.SemiBold,
                    ),
                    color = c.textSecondary,
                    modifier = Modifier.padding(start = 6.dp, top = if (dueReminders.isNotEmpty()) 8.dp else 4.dp, bottom = 2.dp),
                )
                SheetOptionGroup {
                    scheduledReminders.forEachIndexed { index, item ->
                        ReminderRow(
                            item = item,
                            showTopDivider = index > 0,
                            onOpen = { onOpenReminder(item.songId, item.takeId) },
                            onClear = { onClearReminder(item.id) },
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun ReminderRow(
    item: ReminderSheetItem,
    showTopDivider: Boolean,
    onOpen: () -> Unit,
    onClear: () -> Unit,
) {
    val c = SongPadTheme.colors
    val isStandalone = item.songId.isBlank() && item.takeId == null
    Column(modifier = Modifier.fillMaxWidth()) {
        if (showTopDivider) {
            HorizontalDivider(
                color = c.divider.copy(alpha = 0.55f),
                thickness = 0.5.dp,
                modifier = Modifier.padding(start = 34.dp),
            )
        }
        Surface(
            onClick = { if (isStandalone) onClear() else onOpen() },
            shape = RoundedCornerShape(Radii.md),
            color = Color.Transparent,
            modifier = Modifier
                .fillMaxWidth()
                .testTag("reminder_row_${item.id}"),
        ) {
            Row(
                modifier = Modifier.padding(vertical = 11.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Icon(
                    imageVector = if (item.isDue) Icons.Outlined.NotificationsActive else Icons.Outlined.Schedule,
                    contentDescription = null,
                    tint = if (item.isDue && !item.isRead) c.accent else c.textSecondary,
                    modifier = Modifier.size(20.dp),
                )
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(
                        text = item.takeTitle?.takeIf { it.isNotBlank() }?.let { "${item.songTitle} · $it" } ?: item.songTitle,
                        style = MaterialTheme.typography.titleSmall.copy(
                            fontWeight = FontWeight.Medium,
                            fontSize = 14.sp,
                        ),
                        color = c.text,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        text = listOfNotNull(
                            item.presetLabel,
                            if (isStandalone) "Custom reminder" else item.dueLabel,
                        ).joinToString(" · "),
                        style = MaterialTheme.typography.bodySmall.copy(fontSize = 12.sp),
                        color = if (item.isDue && !item.isRead) c.accent else c.textSecondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                IconButton(
                    onClick = onClear,
                    modifier = Modifier.size(32.dp),
                ) {
                    Icon(
                        imageVector = Icons.Default.Close,
                        contentDescription = "Clear reminder",
                        tint = c.textSecondary,
                        modifier = Modifier.size(16.dp),
                    )
                }
            }
        }
    }
}
