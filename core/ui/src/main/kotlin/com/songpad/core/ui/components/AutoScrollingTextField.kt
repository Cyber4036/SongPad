package com.songpad.core.ui.components

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp

/**
 * Multi-line lyrics/text editor that automatically scrolls its viewport to keep the active
 * text cursor visible as lines grow beyond the visible area (essential in landscape with IME).
 */
@Composable
fun AutoScrollingLyricField(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    textStyle: TextStyle,
    placeholderColor: Color,
    cursorColor: Color,
    modifier: Modifier = Modifier,
    autoFocus: Boolean = false,
    onAutoFocused: () -> Unit = {},
    onFocusChanged: (Boolean) -> Unit = {},
    minLines: Int = 1,
    maxLines: Int = Int.MAX_VALUE,
) {
    var tfv by remember {
        mutableStateOf(TextFieldValue(text = value, selection = TextRange(value.length)))
    }
    LaunchedEffect(value) {
        if (value != tfv.text) {
            tfv = TextFieldValue(
                text = value,
                selection = TextRange(tfv.selection.end.coerceIn(0, value.length)),
            )
        }
    }

    val scrollState = rememberScrollState()
    var viewportHeightPx by remember { mutableIntStateOf(0) }
    var layoutResult by remember { mutableStateOf<TextLayoutResult?>(null) }
    val bottomMarginPx = with(LocalDensity.current) { 16.dp.roundToPx() }
    val focusRequester = remember { FocusRequester() }
    val keyboardController = LocalSoftwareKeyboardController.current

    LaunchedEffect(autoFocus) {
        if (autoFocus) {
            runCatching { focusRequester.requestFocus() }
            keyboardController?.show()
            onAutoFocused()
        }
    }

    // Keep the active cursor rect inside the visible scroll viewport whenever text, selection,
    // layout, or viewport height (e.g. IME animation) changes.
    LaunchedEffect(tfv.text, tfv.selection, layoutResult, viewportHeightPx) {
        val layout = layoutResult ?: return@LaunchedEffect
        if (viewportHeightPx <= 0) return@LaunchedEffect
        val offset = tfv.selection.end.coerceIn(0, layout.layoutInput.text.length)
        val cursorRect = layout.getCursorRect(offset)
        val visibleTop = scrollState.value.toFloat()
        val visibleBottom = visibleTop + viewportHeightPx.toFloat()
        when {
            cursorRect.bottom + bottomMarginPx > visibleBottom -> {
                val target = (cursorRect.bottom + bottomMarginPx - viewportHeightPx).toInt()
                    .coerceIn(0, scrollState.maxValue)
                scrollState.scrollTo(target)
            }
            cursorRect.top < visibleTop -> {
                val target = (cursorRect.top - bottomMarginPx / 2f).toInt()
                    .coerceIn(0, scrollState.maxValue)
                scrollState.scrollTo(target)
            }
        }
    }

    Box(
        modifier = modifier
            .onSizeChanged { viewportHeightPx = it.height }
            .verticalScroll(scrollState),
    ) {
        BasicTextField(
            value = tfv,
            onValueChange = { next ->
                val textChanged = next.text != tfv.text
                tfv = next
                if (textChanged) {
                    onValueChange(next.text)
                }
            },
            textStyle = textStyle,
            cursorBrush = SolidColor(cursorColor),
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
            minLines = minLines,
            maxLines = maxLines,
            onTextLayout = { layoutResult = it },
            modifier = Modifier
                .fillMaxWidth()
                .focusRequester(focusRequester)
                .onFocusChanged { onFocusChanged(it.isFocused) },
            decorationBox = { inner ->
                Box(Modifier.fillMaxWidth()) {
                    if (tfv.text.isEmpty()) {
                        Text(
                            text = placeholder,
                            style = textStyle,
                            color = placeholderColor,
                        )
                    }
                    inner()
                }
            },
        )
    }
}
