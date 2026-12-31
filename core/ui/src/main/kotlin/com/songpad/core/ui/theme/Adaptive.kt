package com.songpad.core.ui.theme

import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.ime
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity

/**
 * True on phone-sized landscape windows (Material 3 `WindowHeightSizeClass.COMPACT`:
 * height < 480dp and wider than tall). Tablets and portrait phones return false so their
 * layouts remain untouched.
 */
@Composable
fun rememberIsCompactLandscape(): Boolean {
    val config = LocalConfiguration.current
    return config.screenHeightDp < 480 && config.screenWidthDp > config.screenHeightDp
}

/** True whenever the software keyboard (IME) is currently visible. */
@Composable
fun rememberIsImeVisible(): Boolean = WindowInsets.ime.getBottom(LocalDensity.current) > 0
