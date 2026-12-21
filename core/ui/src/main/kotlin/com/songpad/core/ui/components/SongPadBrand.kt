package com.songpad.core.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.songpad.core.ui.R
import com.songpad.core.ui.theme.SongPadTheme

/**
 * Reusable SongPad brand emblem rendered as a clean circle (`CircleShape`) with dynamic
 * monochrome styling that adapts automatically across all themes and Light/Dark variants
 * (Warm, Dark, Light/Lavender, Mono).
 */
@Composable
fun SongPadBrandTile(
    modifier: Modifier = Modifier,
    size: Dp = 40.dp,
    elevation: Dp = 1.dp,
    contentDescription: String? = "SongPad",
    containerColor: Color = SongPadTheme.colors.surface,
    contentColor: Color = SongPadTheme.colors.text,
    borderColor: Color = SongPadTheme.colors.divider,
) {
    val strokeWidth = if (size >= 56.dp) 1.25.dp else 1.dp

    Surface(
        modifier = modifier
            .size(size)
            .then(
                if (contentDescription != null) {
                    Modifier.semantics { this.contentDescription = contentDescription }
                } else {
                    Modifier
                }
            ),
        shape = CircleShape,
        color = containerColor,
        contentColor = contentColor,
        border = BorderStroke(strokeWidth, borderColor),
        shadowElevation = elevation,
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .clip(CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            Image(
                painter = painterResource(R.drawable.ic_songpad_brand_monochrome),
                contentDescription = null,
                contentScale = ContentScale.Fit,
                colorFilter = ColorFilter.tint(contentColor),
                modifier = Modifier
                    .fillMaxSize()
                    .graphicsLayer {
                        // Scale the 108dp adaptive monochrome vector so the circular ring and eighth-note
                        // sit crisply inside the circular badge with balanced breathing room.
                        scaleX = 1.50f
                        scaleY = 1.50f
                    },
            )
        }
    }
}
