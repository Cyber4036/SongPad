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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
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
 * Lightweight bottom sheet displaying due and upcoming user-scheduled reminders,
 * opened from the Bell button in [HeaderActionCluster].
 */
@Composable
fun RemindersSheet(
    dueReminders: List<ReminderSheetItem>,
    scheduledReminders: List<ReminderSheetItem>,
    onDismiss: () -> Unit,
    onOpenReminder: (songId: String, takeId: String?) -> Unit,
    onClearReminder: (id: String) -> Unit,
    onMarkAllRead: (() -> Unit)? = null,
) {
    val c = SongPadTheme.colors
    val hasAny = dueReminders.isNotEmpty() || scheduledReminders.isNotEmpty()

    SongPadBottomSheet(
        onDismiss = onDismiss,
        title = "Reminders",
        subtitle = if (hasAny) {
            "Tap a reminder to jump straight back to that song or take."
        } else {
            "No reminders set yet. Use a song or take menu to schedule one."
        },
    ) {
        if (!hasAny) {
            Surface(
                shape = RoundedCornerShape(Radii.card),
                color = c.surface,
                border = BorderStroke(1.dp, c.divider),
                modifier = Modifier
                    .fillMaxWidth()
                    .testTag("reminders_empty_state"),
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 18.dp),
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
                            text = "Pick Later today, Tomorrow, or In 3 days from any song's menu.",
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
                        .padding(top = 2.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = "Due",
                        style = MaterialTheme.typography.labelSmall.copy(
                            fontSize = 11.sp,
                            letterSpacing = 0.8.sp,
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
                dueReminders.forEach { item ->
                    ReminderRowCard(
                        item = item,
                        onOpen = { onOpenReminder(item.songId, item.takeId) },
                        onClear = { onClearReminder(item.id) },
                    )
                }
            }

            if (scheduledReminders.isNotEmpty()) {
                if (dueReminders.isNotEmpty()) {
                    Spacer(Modifier.height(Spacing.xs))
                }
                Text(
                    text = "Scheduled",
                    style = MaterialTheme.typography.labelSmall.copy(
                        fontSize = 11.sp,
                        letterSpacing = 0.8.sp,
                        fontWeight = FontWeight.SemiBold,
                    ),
                    color = c.textSecondary,
                    modifier = Modifier.padding(top = 2.dp),
                )
                scheduledReminders.forEach { item ->
                    ReminderRowCard(
                        item = item,
                        onOpen = { onOpenReminder(item.songId, item.takeId) },
                        onClear = { onClearReminder(item.id) },
                    )
                }
            }
        }
    }
}

@Composable
private fun ReminderRowCard(
    item: ReminderSheetItem,
    onOpen: () -> Unit,
    onClear: () -> Unit,
) {
    val c = SongPadTheme.colors
    Surface(
        onClick = onOpen,
        shape = RoundedCornerShape(Radii.md),
        color = if (item.isDue) c.accent100.copy(alpha = 0.55f) else c.surface,
        border = BorderStroke(
            width = 1.dp,
            color = if (item.isDue) c.accent.copy(alpha = 0.35f) else c.divider,
        ),
        modifier = Modifier
            .fillMaxWidth()
            .testTag("reminder_row_${item.id}"),
    ) {
        Row(
            modifier = Modifier.padding(start = 14.dp, end = 6.dp, top = 11.dp, bottom = 11.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Box(
                modifier = Modifier
                    .size(8.dp)
                    .background(if (item.isDue) c.accent else c.textTertiary, CircleShape),
            )
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    text = item.takeTitle?.takeIf { it.isNotBlank() }?.let { "${item.songTitle} · $it" } ?: item.songTitle,
                    style = MaterialTheme.typography.titleSmall.copy(
                        fontWeight = FontWeight.SemiBold,
                        fontSize = 14.sp,
                    ),
                    color = c.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = listOfNotNull(item.presetLabel, item.dueLabel).joinToString(" · "),
                    style = MaterialTheme.typography.bodySmall.copy(fontSize = 12.sp),
                    color = if (item.isDue && !item.isRead) c.accent800 else c.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            IconButton(
                onClick = onClear,
                modifier = Modifier.size(34.dp),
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
