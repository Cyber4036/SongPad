package com.songpad.core.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import com.songpad.core.ui.R

/**
 * Reusable SongPad brand emblem tile matching `songpad_icon_tile.svg` from the official icon pack:
 * - Rounded squircle (`22%` corner radius, matching `224 / 1024` from the master tile)
 * - Deep plum radial studio backdrop (`#1E1022` -> `#100913` -> `#07040A`) with subtle warm copper & violet glows
 * - Native vector rendering of `ic_songpad_brand_background` (wave contours) and `ic_songpad_brand_foreground`
 *   (rose-gold S-swoosh eighth-note + sweep-gradient ring) scaled to the tile's live zone
 * - Iridescent gold-to-violet rim border (`#F8CFA4` -> `#D79A6C` -> `#8E5BC8` -> `#A06CE6`)
 */
@Composable
fun SongPadBrandTile(
    modifier: Modifier = Modifier,
    size: Dp = 40.dp,
    cornerRadius: Dp = (size.value * 0.22f).dp,
    elevation: Dp = 2.dp,
    contentDescription: String? = "SongPad",
) {
    val context = LocalContext.current
    val bgDrawable = remember(context) {
        runCatching { ContextCompat.getDrawable(context, R.drawable.ic_songpad_brand_background)?.mutate() }.getOrNull()
    }
    val fgDrawable = remember(context) {
        runCatching { ContextCompat.getDrawable(context, R.drawable.ic_songpad_brand_foreground)?.mutate() }.getOrNull()
    }

    val shape = RoundedCornerShape(cornerRadius)
    val rimColors = remember {
        listOf(
            Color(0xFFF8CFA4),
            Color(0xFFD79A6C),
            Color(0xFF8E5BC8),
            Color(0xFFA06CE6),
        )
    }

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
        shape = shape,
        color = Color(0xFF100913),
        shadowElevation = elevation,
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .clip(shape),
            contentAlignment = Alignment.Center,
        ) {
            Canvas(modifier = Modifier.fillMaxSize()) {
                val w = this.size.width
                val h = this.size.height
                if (w <= 0f || h <= 0f) return@Canvas

                // 1. Base radial background matching songpad_icon_tile.svg
                drawRect(
                    brush = Brush.radialGradient(
                        0.0f to Color(0xFF1E1022),
                        0.55f to Color(0xFF100913),
                        1.0f to Color(0xFF07040A),
                        center = Offset(w * 0.5f, h * 0.46f),
                        radius = w * 0.72f,
                    ),
                )

                // 2. Subtle ambient studio glows (top-left copper, right violet, bottom warm amber)
                drawCircle(
                    brush = Brush.radialGradient(
                        0.0f to Color(0x29B06A3C),
                        1.0f to Color.Transparent,
                        center = Offset(w * 0.08f, h * 0.12f),
                        radius = w * 0.45f,
                    ),
                    radius = w * 0.45f,
                    center = Offset(w * 0.08f, h * 0.12f),
                )
                drawCircle(
                    brush = Brush.radialGradient(
                        0.0f to Color(0x38F0A068),
                        1.0f to Color.Transparent,
                        center = Offset(w * 0.5f, h * 0.98f),
                        radius = w * 0.42f,
                    ),
                    radius = w * 0.42f,
                    center = Offset(w * 0.5f, h * 0.98f),
                )

                // 3. Render the 108dp adaptive vector layers scaled to the tile's live zone (1.36x around center)
                drawIntoCanvas { canvas ->
                    val nc = canvas.nativeCanvas
                    val saveCount = nc.save()
                    val scale = 1.36f
                    nc.scale(scale, scale, w * 0.5f, h * 0.5f)
                    val intW = w.toInt().coerceAtLeast(1)
                    val intH = h.toInt().coerceAtLeast(1)
                    bgDrawable?.let {
                        it.setBounds(0, 0, intW, intH)
                        it.draw(nc)
                    }
                    fgDrawable?.let {
                        it.setBounds(0, 0, intW, intH)
                        it.draw(nc)
                    }
                    nc.restoreToCount(saveCount)
                }

                // 4. Iridescent rim border from songpad_icon_tile.svg
                val strokePx = (w * 0.028f).coerceIn(1.dp.toPx(), 2.2.dp.toPx())
                val inset = strokePx * 0.5f
                val cr = (cornerRadius.toPx() - inset).coerceAtLeast(2f)
                drawRoundRect(
                    brush = Brush.linearGradient(
                        colors = rimColors,
                        start = Offset.Zero,
                        end = Offset(w, h * 0.4f),
                    ),
                    topLeft = Offset(inset, inset),
                    size = Size(w - strokePx, h - strokePx),
                    cornerRadius = CornerRadius(cr, cr),
                    alpha = 0.82f,
                    style = Stroke(width = strokePx),
                )
            }
        }
    }
}
