package com.songpad.core.ui.components

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.songpad.core.ui.icons.SongPadIcons
import com.songpad.core.ui.theme.Radii
import com.songpad.core.ui.theme.SongPadFonts
import com.songpad.core.ui.theme.SongPadTheme
import com.songpad.core.ui.theme.Spacing
import com.songpad.core.ui.theme.rememberIsCompactLandscape

private val SplitPillInnerCorner = 11.dp
private val SplitPillGap = 3.dp
private val HeaderActionSize = 40.dp
private val SplitPillHalfWidth = 44.dp

/** Top-left back/close, title, upper-right actions (Phase 0 §6, §14, §15). */
@Composable
fun SongPadTopBar(
    title: String?,
    onBack: (() -> Unit)?,
    modifier: Modifier = Modifier,
    backContentDescription: String = "Back",
    useCloseIcon: Boolean = false,
    centeredTitle: Boolean = false,
    actions: @Composable RowScope.() -> Unit = {},
) {
    val c = SongPadTheme.colors
    val compactLandscape = rememberIsCompactLandscape()
    if (centeredTitle) {
        Box(
            modifier = modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp, vertical = if (compactLandscape) 6.dp else 12.dp),
        ) {
            if (onBack != null) {
                Surface(
                    onClick = onBack,
                    shape = CircleShape,
                    color = c.surface,
                    contentColor = c.text,
                    shadowElevation = if (c.isDark) 0.dp else 3.dp,
                    modifier = Modifier
                        .align(Alignment.CenterStart)
                        .size(40.dp)
                        .semantics { contentDescription = backContentDescription },
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Icon(
                            imageVector = if (useCloseIcon) Icons.Default.Close else Icons.AutoMirrored.Filled.KeyboardArrowLeft,
                            contentDescription = null,
                            tint = c.text,
                            modifier = Modifier.size(22.dp),
                        )
                    }
                }
            }
            if (title != null) {
                Text(
                    title,
                    style = MaterialTheme.typography.headlineSmall.copy(
                        fontFamily = SongPadFonts.heading,
                        fontSize = 20.sp,
                    ),
                    color = c.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.align(Alignment.Center),
                )
            }
            Row(
                modifier = Modifier.align(Alignment.CenterEnd),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically,
                content = actions,
            )
        }
        return
    }
    Row(
        modifier
            .fillMaxWidth()
            .padding(
                start = Spacing.screen - 6.dp,
                end = Spacing.screen - 6.dp,
                top = if (compactLandscape) 6.dp else 12.dp,
                bottom = if (compactLandscape) 4.dp else 6.dp,
            ),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (onBack != null) {
            IconAction(
                icon = if (useCloseIcon) Icons.Default.Close else Icons.AutoMirrored.Filled.KeyboardArrowLeft,
                contentDescription = backContentDescription,
                onClick = onBack,
                outlined = true,
            )
        }
        if (title != null) {
            Text(
                title,
                style = MaterialTheme.typography.headlineSmall.copy(fontFamily = SongPadFonts.heading, fontSize = 20.sp),
                color = c.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f).padding(horizontal = if (onBack == null) 6.dp else Spacing.xs),
            )
        } else {
            Spacer(Modifier.weight(1f))
        }
        Row(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically,
            content = actions,
        )
    }
}

/**
 * Editorial screen header: Caprasimo display heading with an optional uppercase tracked kicker
 * and right-aligned action buttons. Kicker defaults to null so the Home/Songs header stays clean.
 */
@Composable
fun EditorialHeader(
    title: String,
    modifier: Modifier = Modifier,
    kicker: String? = null,
    kickerColor: Color = SongPadTheme.colors.accent,
    leadingContent: (@Composable () -> Unit)? = null,
    actions: @Composable RowScope.() -> Unit = {},
) {
    val c = SongPadTheme.colors
    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(start = Spacing.screen, end = Spacing.screen, top = 18.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (leadingContent != null) {
            leadingContent()
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            if (!kicker.isNullOrBlank()) {
                Text(
                    kicker.uppercase(),
                    style = MaterialTheme.typography.labelSmall.copy(
                        fontSize = 10.5.sp,
                        letterSpacing = 1.2.sp,
                        fontWeight = FontWeight.SemiBold,
                    ),
                    color = kickerColor,
                )
            }
            Text(
                title,
                style = MaterialTheme.typography.headlineMedium.copy(
                    fontFamily = SongPadFonts.heading,
                    fontSize = 25.sp,
                    lineHeight = 29.sp,
                ),
                color = c.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            content = actions,
        )
    }
}

/**
 * Compact 3-button header action cluster (Claude mobile UI style):
 * paired split-pill `Search | Bell•` buttons (outer corners fully rounded, inner facing corners
 * softly rounded at 11.dp, 3.dp gap) beside a separate circular `Settings` icon button.
 */
@Composable
fun HeaderActionCluster(
    onSearchClick: () -> Unit,
    onRemindersClick: () -> Unit,
    onSettingsClick: () -> Unit,
    modifier: Modifier = Modifier,
    hasUnreadReminders: Boolean = false,
    searchActive: Boolean = false,
    searchContentDescription: String = "Search",
    remindersContentDescription: String = "Reminders",
    settingsContentDescription: String = "Settings",
) {
    val c = SongPadTheme.colors
    val searchBg by animateColorAsState(
        targetValue = if (searchActive) c.accent100 else c.surface,
        animationSpec = tween(160),
        label = "header-search-bg",
    )
    val searchTint by animateColorAsState(
        targetValue = if (searchActive) c.accent800 else c.text,
        animationSpec = tween(160),
        label = "header-search-tint",
    )
    val floatElevation = if (c.isDark) 0.dp else 3.dp

    val searchShape = RoundedCornerShape(
        topStart = Radii.pill,
        bottomStart = Radii.pill,
        topEnd = SplitPillInnerCorner,
        bottomEnd = SplitPillInnerCorner,
    )
    val bellShape = RoundedCornerShape(
        topStart = SplitPillInnerCorner,
        bottomStart = SplitPillInnerCorner,
        topEnd = Radii.pill,
        bottomEnd = Radii.pill,
    )

    Row(
        modifier = modifier,
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Spacing.sm),
    ) {
        // Paired split-pill: Search | Bell•
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(SplitPillGap),
        ) {
            Surface(
                onClick = onSearchClick,
                shape = searchShape,
                color = searchBg,
                contentColor = searchTint,
                shadowElevation = floatElevation,
                modifier = Modifier
                    .height(HeaderActionSize)
                    .width(SplitPillHalfWidth)
                    .testTag("header_search_button")
                    .semantics { contentDescription = searchContentDescription },
            ) {
                Box(contentAlignment = Alignment.Center) {
                    Icon(
                        imageVector = Icons.Default.Search,
                        contentDescription = null,
                        tint = searchTint,
                        modifier = Modifier.size(19.dp),
                    )
                }
            }
            Surface(
                onClick = onRemindersClick,
                shape = bellShape,
                color = c.surface,
                contentColor = c.text,
                shadowElevation = floatElevation,
                modifier = Modifier
                    .height(HeaderActionSize)
                    .width(SplitPillHalfWidth)
                    .testTag("header_bell_button")
                    .semantics {
                        contentDescription = if (hasUnreadReminders) {
                            "$remindersContentDescription (unread)"
                        } else {
                            remindersContentDescription
                        }
                    },
            ) {
                Box(contentAlignment = Alignment.Center) {
                    Icon(
                        imageVector = SongPadIcons.Bell,
                        contentDescription = null,
                        tint = c.text,
                        modifier = Modifier.size(19.dp),
                    )
                    if (hasUnreadReminders) {
                        Box(
                            modifier = Modifier
                                .align(Alignment.TopEnd)
                                .offset(x = (-10).dp, y = 9.dp)
                                .size(8.dp)
                                .background(c.accent, CircleShape)
                                .border(1.5.dp, c.surface, CircleShape)
                                .testTag("header_bell_unread_dot"),
                        )
                    }
                }
            }
        }

        // Separate circular Settings button
        Surface(
            onClick = onSettingsClick,
            shape = CircleShape,
            color = c.surface,
            contentColor = c.text,
            shadowElevation = floatElevation,
            modifier = Modifier
                .size(HeaderActionSize)
                .testTag("header_settings_button")
                .semantics { contentDescription = settingsContentDescription },
        ) {
            Box(contentAlignment = Alignment.Center) {
                Icon(
                    imageVector = Icons.Outlined.Settings,
                    contentDescription = null,
                    tint = c.text,
                    modifier = Modifier.size(19.dp),
                )
            }
        }
    }
}

/**
 * Smoothly expanding pill search input replacing a permanent search bar.
 * Requests focus and opens the software keyboard automatically when [expanded] becomes true,
 * and hides the keyboard when collapsed or when the IME Search action is pressed.
 */
@Composable
fun ExpandableSearchBar(
    expanded: Boolean,
    query: String,
    onQueryChange: (String) -> Unit,
    onCollapse: () -> Unit,
    modifier: Modifier = Modifier,
    placeholder: String = "Search songs, lyrics, notes",
    onSearchAction: (() -> Unit)? = null,
) {
    val focusRequester = remember { FocusRequester() }
    val keyboardController = LocalSoftwareKeyboardController.current

    LaunchedEffect(expanded) {
        if (expanded) {
            focusRequester.requestFocus()
            keyboardController?.show()
        } else {
            keyboardController?.hide()
        }
    }

    AnimatedVisibility(
        visible = expanded,
        enter = expandVertically(animationSpec = tween(200), expandFrom = Alignment.Top) + fadeIn(tween(180)),
        exit = shrinkVertically(animationSpec = tween(160), shrinkTowards = Alignment.Top) + fadeOut(tween(130)),
        modifier = modifier,
    ) {
        PillSearchBar(
            query = query,
            onQueryChange = onQueryChange,
            placeholder = placeholder,
            focusRequester = focusRequester,
            onSearchAction = {
                keyboardController?.hide()
                onSearchAction?.invoke()
            },
            onDismiss = {
                keyboardController?.hide()
                onCollapse()
            },
            modifier = Modifier.padding(horizontal = Spacing.screen, vertical = 4.dp),
        )
    }
}

/** Inline pill search input ("Search songs, lyrics, notes"). */
@Composable
fun PillSearchBar(
    query: String,
    onQueryChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    placeholder: String = "Search songs, lyrics, notes",
    onSearchAction: (() -> Unit)? = null,
    focusRequester: FocusRequester? = null,
    onDismiss: (() -> Unit)? = null,
) {
    val c = SongPadTheme.colors
    val fieldModifier = Modifier
        .fillMaxWidth()
        .then(if (focusRequester != null) Modifier.focusRequester(focusRequester) else Modifier)

    Surface(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(Radii.pill),
        color = c.surface,
        contentColor = c.text,
        shadowElevation = if (c.isDark) 0.dp else 2.dp,
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 15.dp, vertical = 9.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(9.dp),
        ) {
            Icon(
                Icons.Default.Search,
                contentDescription = null,
                tint = c.text.copy(alpha = 0.5f),
                modifier = Modifier.size(17.dp),
            )
            Box(Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
                if (query.isEmpty()) {
                    Text(
                        placeholder,
                        style = MaterialTheme.typography.bodyMedium.copy(fontSize = 14.sp),
                        color = c.text.copy(alpha = 0.45f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                BasicTextField(
                    value = query,
                    onValueChange = onQueryChange,
                    singleLine = true,
                    textStyle = MaterialTheme.typography.bodyMedium.copy(fontSize = 14.sp, color = c.text),
                    cursorBrush = SolidColor(c.accent),
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                    keyboardActions = KeyboardActions(onSearch = { onSearchAction?.invoke() }),
                    modifier = fieldModifier,
                )
            }
            if (query.isNotEmpty()) {
                IconButton(
                    onClick = { onQueryChange("") },
                    modifier = Modifier.size(22.dp),
                ) {
                    Icon(
                        Icons.Default.Close,
                        contentDescription = "Clear search",
                        tint = c.textSecondary,
                        modifier = Modifier.size(15.dp),
                    )
                }
            } else if (onDismiss != null) {
                IconButton(
                    onClick = onDismiss,
                    modifier = Modifier.size(22.dp),
                ) {
                    Icon(
                        Icons.Default.Close,
                        contentDescription = "Close search",
                        tint = c.textSecondary,
                        modifier = Modifier.size(15.dp),
                    )
                }
            }
        }
    }
}
