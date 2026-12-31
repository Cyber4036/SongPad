package com.songpad.core.model.export

import com.songpad.core.model.take.AudioFormat

/** Phase 0 §13 conceptual modes, plus MIDI-only direct export for piano takes. */
enum class ExportMode { EVERYTHING, AUDIO_TAKES, LYRICS_ONLY, MIDI_ONLY }

/** Archive container format for multi-file song exports: `.songpad` opens directly in SongPad; `.zip` is universal. */
enum class BundleContainerFormat(val extension: String, val mimeType: String) {
    SONGPAD("songpad", AudioFormat.MIME_SONGPAD_PROJECT),
    ZIP("zip", "application/zip"),
}

/** §12.4. The user-facing label is normative: a WAV decoded from AAC is never "lossless". */
enum class ExportAudioFormat(val extension: String, val mime: String) {
    STORED("", ""),          // direct copy of what is stored: m4a or flac
    WAV("wav", AudioFormat.MIME_WAV),
    MP3("mp3", AudioFormat.MIME_MP3),
    ;

    /** Label for the confirmation screen given the take's stored format. */
    fun label(sourceIsLossless: Boolean): String = when (this) {
        STORED -> if (sourceIsLossless) "Lossless (FLAC)" else "Compressed — small files (M4A)"
        WAV -> if (sourceIsLossless) "Uncompressed — for DAWs (bit-exact from lossless)" else "Uncompressed — for DAWs (decoded from compressed source)"
        MP3 -> "MP3 — universal compatibility"
    }
}

/** What an encoder receives (§12.5). Encoders never learn which quality mode produced it. */
data class ExportSource(
    val takeId: String,
    val relativePath: String,
    val mimeType: String,
    val isLossless: Boolean,
    val durationMs: Long,
    val byteSize: Long,
)

data class ExportRequest(
    val songId: String,
    val mode: ExportMode,
    val audioFormat: ExportAudioFormat,
    /** Optional specific take ID when exporting a single take directly. */
    val takeId: String? = null,
    /** Container format when exporting a multi-file song bundle. */
    val bundleFormat: BundleContainerFormat = BundleContainerFormat.SONGPAD,
)

/** Phase 0 §20 "ExportJob — transient state object if needed". The §17 state set. */
sealed interface ExportState {
    data class Selecting(val request: ExportRequest, val summary: ExportSummary?) : ExportState
    data class Preparing(val progress: Float, val currentItem: String?) : ExportState
    data class Success(
        val bundleName: String,
        val byteSize: Long,
        val mimeType: String = "application/zip",
    ) : ExportState
    data class Failure(val error: com.songpad.core.model.error.DomainError) : ExportState
    data object Cancelled : ExportState
}

/** The export screen summarizes what will be included before confirmation (Phase 0 §13). */
data class ExportSummary(
    val songName: String,
    val takeCount: Int,
    val midiCount: Int,
    val sectionCount: Int,
    val noteCount: Int,
    val losslessTakeCount: Int,
    val estimatedBytes: Long,
    val outputFileName: String = "",
    val outputMimeType: String = "application/zip",
    val selectedTakeName: String? = null,
    val selectedTakeHasMidi: Boolean = false,
) {
    val hasLossyTakes: Boolean get() = takeCount > losslessTakeCount
}

/** Detected content type in the unified import pipeline (Identify → Validate → Preview → Import). */
enum class ImportFileKind {
    SONG_BUNDLE,
    AUDIO,
    MIDI,
    LYRICS,
}

/** Where staged audio, MIDI, or lyrics items should be placed on commit. */
sealed interface ImportDestination {
    /** Leave audio/MIDI as unfiled takes and lyrics as standalone documents in the Library. */
    data object Unfiled : ImportDestination
    /** Add imported items into an existing song. */
    data class ExistingSong(val songId: String) : ImportDestination
    /** Create a new song with [name] and place all imported items inside it. */
    data class NewSong(val name: String) : ImportDestination
}

/**
 * Staged, validated preview of a single incoming file (from Share sheet, Open With, or SAF picker).
 * Stored in `files/tmp/` until committed or discarded so expired temporary `content://` URI grants never break import.
 */
data class StagedImportItem(
    val id: String,
    val stagedPath: String,
    val displayName: String,
    val mimeType: String?,
    val kind: ImportFileKind,
    val byteSize: Long,
    val contentHash: String,
    val durationMs: Long = 0L,
    val suggestedTitle: String = displayName.substringBeforeLast('.').ifBlank { displayName },
    val bundleSongName: String? = null,
    val bundleTakeCount: Int = 0,
    val bundleSectionCount: Int = 0,
    val bundleNoteCount: Int = 0,
    val midiNoteCount: Int = 0,
    val lyricsPreviewSnippet: String? = null,
    val duplicateWarning: String? = null,
)

/** Result of importing a song bundle (.zip/.songpad/.bin), standalone audio/MIDI take, or plain-text lyrics (.txt). */
sealed interface ImportResult {
    data class SongBundleImported(
        val songId: String,
        val songName: String,
        val takeCount: Int,
        val sectionCount: Int,
        val noteCount: Int,
    ) : ImportResult

    data class TakeImported(
        val takeId: String,
        val takeName: String,
        val songId: String?,
        val durationMs: Long,
        val isMidi: Boolean = false,
    ) : ImportResult

    data class LyricsImported(
        val documentId: String,
        val documentName: String,
        val songId: String?,
        val sectionCount: Int,
    ) : ImportResult
}

/** Unified round-trip importer for song bundles (.songpad / .zip), audio, MIDI (.mid), and lyrics (.txt / shared text). */
interface SongPadImporter {
    suspend fun importFromStream(
        displayName: String,
        mimeType: String?,
        targetSongId: String? = null,
        openStream: () -> java.io.InputStream?,
    ): Result<ImportResult>

    /** Stage 1 (Identify + Validate + Duplicate Check): copies stream to temp storage and returns preview metadata. */
    suspend fun stageImportStream(
        displayName: String,
        mimeType: String?,
        openStream: () -> java.io.InputStream?,
    ): Result<StagedImportItem>

    /** Stage 2 (Commit): imports a previously staged item into [destination] and cleans up its staged file. */
    suspend fun commitStagedImport(
        item: StagedImportItem,
        destination: ImportDestination,
    ): Result<ImportResult>

    /** Deletes any temporary staged file when the user cancels or removes an item from the preview sheet. */
    fun discardStagedImport(item: StagedImportItem)
}
