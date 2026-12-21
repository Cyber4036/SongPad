package com.songpad.feature.nudges

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.songpad.core.model.nudge.ReminderItem
import com.songpad.core.model.nudge.ReminderSummary
import com.songpad.core.ui.components.ConfirmDialog
import com.songpad.core.ui.components.EditorialHeader
import com.songpad.core.ui.components.EmptyState
import com.songpad.core.ui.icons.SongPadIcons
import com.songpad.core.ui.theme.SongPadFonts
import com.songpad.core.ui.theme.SongPadTheme
import com.songpad.core.ui.theme.Spacing
import java.text.DateFormat
import java.util.Date

@Composable
fun NudgesScreen(
    onOpenSong: (String) -> Unit,
    onOpenTake: (String) -> Unit,
    onOpenLibrary: () -> Unit,
    onLaunchPiano: () -> Unit = {},
    onLaunchLyrics: () -> Unit = {},
    viewModel: NudgesViewModel = hiltViewModel(),
) {
    val context = LocalContext.current
    val state by viewModel.state.collectAsStateWithLifecycle()
    val c = SongPadTheme.colors
    val permissionLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { viewModel.setNotificationPermission(it) }

    LaunchedEffect(Unit) {
        if (Build.VERSION.SDK_INT >= 33) {
            viewModel.setNotificationPermission(
                ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == android.content.pm.PackageManager.PERMISSION_GRANTED,
            )
        }
        viewModel.navigation.collect { nav ->
            when (nav) {
                is NudgeNavigation.Song -> onOpenSong(nav.songId)
                is NudgeNavigation.Take -> onOpenTake(nav.takeId)
                NudgeNavigation.Library -> onOpenLibrary()
                NudgeNavigation.RequestNotificationPermission -> if (Build.VERSION.SDK_INT >= 33) {
                    permissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                }
            }
        }
    }

    Box(Modifier.fillMaxSize()) {
        Column(Modifier.fillMaxSize()) {
            EditorialHeader(
                kicker = "Your schedule",
                title = "Reminders",
                kickerColor = c.accent2_800,
            )
            Text(
                text = "Reminders you set from any song or take's options sheet. Delivered offline with no automatic prompts.",
                style = MaterialTheme.typography.bodyMedium.copy(fontSize = 13.sp, lineHeight = 19.sp),
                color = c.textSecondary,
                modifier = Modifier.padding(start = 20.dp, end = 20.dp, bottom = 12.dp),
            )

            when (val s = state) {
                NudgesState.Loading -> Unit
                NudgesState.Empty -> EmptyState(
                    icon = SongPadIcons.Bell,
                    title = "No reminders yet",
                    body = "Open a song or take's options sheet and choose Set reminder to revisit it later.",
                )
                is NudgesState.Active -> {
                    if (!s.notificationsGranted) {
                        Text(
                            text = "Notifications are off, so reminders only appear here. Turn them on in system settings to get alerts on the lock screen.",
                            modifier = Modifier.padding(horizontal = Spacing.screen, vertical = Spacing.xs),
                            style = MaterialTheme.typography.bodySmall,
                            color = c.textSecondary,
                        )
                    }
                    ReminderList(
                        summary = s.summary,
                        onOpen = viewModel::openReminder,
                        onClear = viewModel::clearReminder,
                    )
                }
                is NudgesState.Disabled -> if (s.summary.reminders.isEmpty()) {
                    EmptyState(
                        icon = SongPadIcons.Bell,
                        title = "No reminders yet",
                        body = "Open a song or take's options sheet and choose Set reminder to revisit it later.",
                    )
                } else {
                    ReminderList(
                        summary = s.summary,
                        onOpen = viewModel::openReminder,
                        onClear = viewModel::clearReminder,
                    )
                }
                is NudgesState.TargetUnavailable -> {
                    ReminderList(
                        summary = s.summary,
                        onOpen = viewModel::openReminder,
                        onClear = viewModel::clearReminder,
                    )
                    ConfirmDialog(
                        title = "That one's gone",
                        body = "The song or take this reminder pointed to was deleted.",
                        confirmLabel = "Open library",
                        destructive = false,
                        onConfirm = { viewModel.dismissUnavailable(goToLibrary = true) },
                        onDismiss = { viewModel.dismissUnavailable(goToLibrary = false) },
                    )
                }
            }
        }
    }
}

@Composable
private fun ReminderList(
    summary: ReminderSummary,
    onOpen: (ReminderItem) -> Unit,
    onClear: (String) -> Unit,
) {
    val c = SongPadTheme.colors
    val due = summary.dueReminders
    val scheduled = summary.scheduledReminders
    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(start = Spacing.screen, end = Spacing.screen, top = 4.dp, bottom = 96.dp),
        verticalArrangement = Arrangement.spacedBy(Spacing.cardGap),
    ) {
        if (due.isNotEmpty()) {
            item(key = "header-due") {
                Text(
                    text = "Due",
                    style = MaterialTheme.typography.labelMedium,
                    color = c.accent800,
                    modifier = Modifier.padding(top = 4.dp, bottom = 2.dp),
                )
            }
            items(due, key = { it.id }) { r ->
                ReminderCard(item = r, onOpen = { onOpen(r) }, onClear = { onClear(r.id) })
            }
        }
        if (scheduled.isNotEmpty()) {
            item(key = "header-scheduled") {
                Text(
                    text = "Scheduled",
                    style = MaterialTheme.typography.labelMedium,
                    color = c.textSecondary,
                    modifier = Modifier.padding(top = 8.dp, bottom = 2.dp),
                )
            }
            items(scheduled, key = { it.id }) { r ->
                ReminderCard(item = r, onOpen = { onOpen(r) }, onClear = { onClear(r.id) })
            }
        }
    }
}

@Composable
private fun ReminderCard(
    item: ReminderItem,
    onOpen: () -> Unit,
    onClear: () -> Unit,
) {
    val c = SongPadTheme.colors
    Surface(
        onClick = onOpen,
        shape = RoundedCornerShape(26.dp),
        color = c.surface,
        border = BorderStroke(1.dp, c.divider),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Row(
            modifier = Modifier.padding(18.dp),
            verticalAlignment = Alignment.Top,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(CircleShape)
                    .background(c.accent100),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = SongPadIcons.Bell,
                    contentDescription = null,
                    tint = c.accent800,
                    modifier = Modifier.size(16.dp),
                )
            }
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = item.title,
                    style = MaterialTheme.typography.titleMedium.copy(
                        fontFamily = SongPadFonts.heading,
                        fontSize = 15.sp,
                    ),
                    color = c.text,
                )
                Spacer(Modifier.height(3.dp))
                Text(
                    text = item.body,
                    style = MaterialTheme.typography.bodyMedium.copy(fontSize = 13.sp, lineHeight = 19.sp),
                    color = c.textSecondary,
                )
                Spacer(Modifier.height(6.dp))
                Text(
                    text = item.dueAtMillis.reminderDueLabel(item.isDue),
                    style = MaterialTheme.typography.labelSmall.copy(fontSize = 11.sp),
                    color = if (item.isDue && !item.isRead) c.accent800 else c.textTertiary,
                )
            }
            Column(horizontalAlignment = Alignment.End) {
                if (!item.isRead && item.isDue) {
                    Box(
                        modifier = Modifier
                            .padding(top = 6.dp, bottom = 4.dp)
                            .size(8.dp)
                            .clip(CircleShape)
                            .background(c.accent),
                    )
                }
                if (!item.isRead) {
                    TextButton(onClick = onClear) {
                        Text(
                            text = "Clear",
                            style = MaterialTheme.typography.labelSmall,
                            color = c.textSecondary,
                        )
                    }
                }
            }
        }
    }
}

private fun Long.reminderDueLabel(isDue: Boolean): String {
    val now = System.currentTimeMillis()
    val diffMs = this - now
    val absHours = kotlin.math.abs(diffMs) / 3_600_000L
    val absDays = absHours / 24L
    if (isDue) {
        return when {
            absHours < 1 -> "Due now"
            absHours < 24 -> "Due today"
            absDays == 1L -> "Due yesterday"
            absDays < 7 -> "Due ${absDays}d ago"
            else -> "Due ${DateFormat.getDateInstance(DateFormat.MEDIUM).format(Date(this))}"
        }
    }
    return when {
        absHours < 1 -> "Later today"
        absHours < 24 -> "In ${absHours}h"
        absDays == 1L -> "Tomorrow"
        else -> DateFormat.getDateInstance(DateFormat.MEDIUM).format(Date(this))
    }
}
