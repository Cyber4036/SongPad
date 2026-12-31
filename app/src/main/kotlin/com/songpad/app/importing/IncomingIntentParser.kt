package com.songpad.app.importing

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import androidx.core.content.IntentCompat

/** Normalized payload extracted from Android `ACTION_VIEW`, `ACTION_SEND`, or `ACTION_SEND_MULTIPLE`. */
data class IncomingImportPayload(
    val uris: List<Uri> = emptyList(),
    val sharedText: String? = null,
    val sharedSubject: String? = null,
    val mimeType: String? = null,
) {
    val isEmpty: Boolean get() = uris.isEmpty() && sharedText.isNullOrBlank()
}

object IncomingIntentParser {

    fun parse(intent: Intent?): IncomingImportPayload? {
        if (intent == null) return null
        val action = intent.action ?: return null

        return when (action) {
            Intent.ACTION_VIEW -> {
                val uri = intent.data ?: return null
                // Internal songpad:// deep links are handled by DeepLinkResolver, not the file importer.
                if (uri.scheme == "songpad") return null
                IncomingImportPayload(uris = listOf(uri), mimeType = intent.type)
            }

            Intent.ACTION_SEND -> {
                val streamUri = IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java)
                    ?: extractClipDataUris(intent).firstOrNull()
                val text = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim()?.takeIf { it.isNotEmpty() }
                val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)?.trim()?.takeIf { it.isNotEmpty() }
                if (streamUri != null) {
                    IncomingImportPayload(uris = listOf(streamUri), mimeType = intent.type)
                } else if (text != null) {
                    IncomingImportPayload(sharedText = text, sharedSubject = subject, mimeType = intent.type ?: "text/plain")
                } else {
                    null
                }
            }

            Intent.ACTION_SEND_MULTIPLE -> {
                val extras = IntentCompat.getParcelableArrayListExtra(intent, Intent.EXTRA_STREAM, Uri::class.java)
                    .orEmpty()
                val uris = (extras + extractClipDataUris(intent)).distinct()
                if (uris.isEmpty()) null else IncomingImportPayload(uris = uris, mimeType = intent.type)
            }

            else -> null
        }
    }

    private fun extractClipDataUris(intent: Intent): List<Uri> {
        val clip = intent.clipData ?: return emptyList()
        val result = ArrayList<Uri>(clip.itemCount)
        for (i in 0 until clip.itemCount) {
            clip.getItemAt(i)?.uri?.let { result += it }
        }
        return result
    }

    fun resolveDisplayName(context: Context, uri: Uri): String {
        val queried = runCatching {
            context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            }
        }.getOrNull()
        return queried?.takeIf { it.isNotBlank() }
            ?: uri.lastPathSegment?.substringAfterLast('/')?.takeIf { it.isNotBlank() }
            ?: "imported_file"
    }
}
