package com.songpad.app.navigation

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.songpad.core.ui.icons.SongPadIcons
import com.songpad.core.ui.theme.Dimens
import com.songpad.core.ui.theme.Radii
import com.songpad.core.ui.theme.SongPadTheme
import com.songpad.core.ui.theme.Spacing

/**
 * Asymmetrical floating capture dock:
 * `[  Lyrics  |  Piano  ]    (  Mic / Record  )`
 *
 * Left floating pill holds Lyrics and Piano quick-capture triggers.
 * Right detached FAB is the primary accent-colored Voice Record button positioned for thumb reach.
 */
@Composable
fun SongPadBottomBar(
    onLyrics: () -> Unit,
    onPiano: () -> Unit,
    onRecord: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = SongPadTheme.colors
    Row(
        modifier = modifier
            .fillMaxWidth()
            .navigationBarsPadding()
            .padding(horizontal = Spacing.screen, vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Surface(
            modifier = Modifier
                .weight(1f)
                .height(Dimens.glassPillHeight),
            shape = RoundedCornerShape(Radii.pill),
            color = c.surface,
            contentColor = c.text,
            border = BorderStroke(1.dp, c.divider),
            shadowElevation = 6.dp,
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                DockAction(
                    label = "Lyrics",
                    icon = SongPadIcons.Lyrics,
                    contentDescription = "Record with Lyrics",
                    onClick = onLyrics,
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxHeight()
                        .testTag("dock_lyrics_button"),
                )
                Box(
                    modifier = Modifier
                        .width(1.dp)
                        .height(24.dp)
                        .background(c.divider),
                )
                DockAction(
                    label = "Piano",
                    icon = SongPadIcons.Piano,
                    contentDescription = "Record with Piano",
                    onClick = onPiano,
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxHeight()
                        .testTag("dock_piano_button"),
                )
            }
        }

        Surface(
            onClick = onRecord,
            shape = CircleShape,
            color = c.accent,
            contentColor = c.onAccent,
            shadowElevation = 8.dp,
            modifier = Modifier
                .size(Dimens.recordFabDetail)
                .sizeIn(minWidth = Dimens.minTouchTarget, minHeight = Dimens.minTouchTarget)
                .testTag("dock_record_button")
                .semantics { contentDescription = "Record voice" },
        ) {
            Box(contentAlignment = Alignment.Center) {
                Icon(
                    imageVector = SongPadIcons.Mic,
                    contentDescription = null,
                    modifier = Modifier.size(26.dp),
                )
            }
        }
    }
}

@Composable
private fun DockAction(
    label: String,
    icon: ImageVector,
    contentDescription: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = SongPadTheme.colors
    Row(
        modifier = modifier
            .sizeIn(minHeight = Dimens.minTouchTarget)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 12.dp)
            .semantics { this.contentDescription = contentDescription },
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            tint = c.text,
            modifier = Modifier.size(19.dp),
        )
        Text(
            text = label,
            style = MaterialTheme.typography.labelLarge.copy(
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
            ),
            color = c.text,
            maxLines = 1,
        )
    }
}
