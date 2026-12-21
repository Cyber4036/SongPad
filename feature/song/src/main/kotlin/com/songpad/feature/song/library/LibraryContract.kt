package com.songpad.feature.song.library

import com.songpad.core.model.lyrics.LyricsDocument
import com.songpad.core.model.song.Song
import com.songpad.core.model.song.SongFilter
import com.songpad.core.model.state.QualityDisclosureState
import com.songpad.core.model.take.Take
import com.songpad.feature.song.detail.NowPlaying

/** Filter chips shown in the horizontally scrollable Library filter row. */
enum class LibraryFilter {
    ALL,
    FAVORITES,
    ONGOING,
    FINISHED,
    REMINDERS,
    ARCHIVED,
    ;

    fun label(): String = when (this) {
        ALL -> "All"
        FAVORITES -> "Favorites"
        ONGOING -> "Ongoing"
        FINISHED -> "Finished"
        REMINDERS -> "Reminders"
        ARCHIVED -> "Archived"
    }

    fun toSongFilterOrNull(): SongFilter? = when (this) {
        ALL -> SongFilter.ALL
        FAVORITES -> SongFilter.FAVORITES
        ONGOING -> SongFilter.ONGOING
        FINISHED -> SongFilter.FINISHED
        REMINDERS -> null
        ARCHIVED -> SongFilter.ARCHIVED
    }

    companion object {
        fun fromSongFilter(filter: SongFilter): LibraryFilter = when (filter) {
            SongFilter.ALL -> ALL
            SongFilter.FAVORITES -> FAVORITES
            SongFilter.ONGOING -> ONGOING
            SongFilter.FINISHED -> FINISHED
            SongFilter.ARCHIVED -> ARCHIVED
        }
    }
}

/** Sort options shown in the lightweight Sort bottom sheet on the Library screen. */
enum class LibrarySortOrder(val label: String) {
    LAST_UPDATED("Last updated"),
    DATE_CREATED("Date created"),
    TITLE_AZ("Title (A–Z)"),
}

/**
 * §17 "Songs" states: EmptyLibrary · Populated · Filtered.
 */
sealed interface LibraryState {
    val filter: LibraryFilter
    val sortOrder: LibrarySortOrder get() = LibrarySortOrder.LAST_UPDATED
    val activeReminderSongIds: Set<String> get() = emptySet()
    val disclosure: QualityDisclosureState
    val nowPlaying: NowPlaying?
    val playbackError: String?
    val isTakeSelectionMode: Boolean get() = false
    val selectedTakeIds: Set<String> get() = emptySet()

    data class Loading(
        override val filter: LibraryFilter = LibraryFilter.ALL,
        override val sortOrder: LibrarySortOrder = LibrarySortOrder.LAST_UPDATED,
    ) : LibraryState {
        override val disclosure get() = QualityDisclosureState.Hidden
        override val nowPlaying get(): NowPlaying? = null
        override val playbackError get(): String? = null
    }

    data class EmptyLibrary(
        override val disclosure: QualityDisclosureState,
        override val playbackError: String? = null,
        override val sortOrder: LibrarySortOrder = LibrarySortOrder.LAST_UPDATED,
    ) : LibraryState {
        override val filter get() = LibraryFilter.ALL
        override val nowPlaying get(): NowPlaying? = null
    }

    /** Unassigned takes and standalone lyrics are accessible here at the top of the Library. */
    data class Populated(
        val songs: List<Song>,
        val unassignedTakes: List<Take>,
        override val disclosure: QualityDisclosureState,
        override val nowPlaying: NowPlaying?,
        val unassignedLyrics: List<LyricsDocument> = emptyList(),
        override val playbackError: String? = null,
        override val isTakeSelectionMode: Boolean = false,
        override val selectedTakeIds: Set<String> = emptySet(),
        override val sortOrder: LibrarySortOrder = LibrarySortOrder.LAST_UPDATED,
        override val activeReminderSongIds: Set<String> = emptySet(),
    ) : LibraryState {
        override val filter get() = LibraryFilter.ALL
    }

    /** A non-default pill is active; `songs` is the filtered list (may be empty — the pill still shows). */
    data class Filtered(
        override val filter: LibraryFilter,
        val songs: List<Song>,
        val unassignedTakes: List<Take>,
        override val disclosure: QualityDisclosureState,
        override val nowPlaying: NowPlaying?,
        val unassignedLyrics: List<LyricsDocument> = emptyList(),
        override val playbackError: String? = null,
        override val isTakeSelectionMode: Boolean = false,
        override val selectedTakeIds: Set<String> = emptySet(),
        override val sortOrder: LibrarySortOrder = LibrarySortOrder.LAST_UPDATED,
        override val activeReminderSongIds: Set<String> = emptySet(),
    ) : LibraryState
}

sealed interface LibrarySheet {
    data object None : LibrarySheet
    /** Lightweight sort sheet opened from the pinned `⇅` icon in the filter row. */
    data object SortOptions : LibrarySheet
    /** Options sheet for an unassigned take (`⋮` button or long-press). */
    data class UnfiledTakeOptions(val take: Take) : LibrarySheet
    /** Phase 0 §24.3: "Add to Song" for an unassigned take — existing songs, or a new one. */
    data class AssignTake(val take: Take, val songs: List<Song>) : LibrarySheet
    data class NewSongForTake(val take: Take) : LibrarySheet
    data class RenameUnfiledTake(val take: Take) : LibrarySheet
    data class ConfirmDeleteTake(val take: Take) : LibrarySheet
    data class ConfirmDeleteTakes(val takes: List<Take>) : LibrarySheet
    /** Standalone lyrics sheets: options, assign to song, create new song, edit standalone lyrics, rename, or delete. */
    data class UnfiledLyricsOptions(val document: LyricsDocument) : LibrarySheet
    data class AssignLyrics(val document: LyricsDocument, val songs: List<Song>) : LibrarySheet
    data class NewSongForLyrics(val document: LyricsDocument) : LibrarySheet
    data class EditStandaloneLyrics(val documentId: String) : LibrarySheet
    data class RenameStandaloneLyrics(val document: LyricsDocument, val returnToEditor: Boolean = true) : LibrarySheet
    data class ConfirmDeleteStandaloneLyrics(val document: LyricsDocument) : LibrarySheet
    /** Song card `•••` options sheet (Capture.html §Songs). */
    data class SongOptions(val song: Song) : LibrarySheet
    data class RenameSong(val song: Song) : LibrarySheet
    data class ConfirmDeleteSong(val song: Song) : LibrarySheet
    /** Import sheet for bundles (.songpad, .zip), standalone audio files, or .txt lyrics. */
    data class Import(
        val isBusy: Boolean = false,
        val statusTitle: String? = null,
        val statusBody: String? = null,
        val isError: Boolean = false,
        val importedSongId: String? = null,
    ) : LibrarySheet
}
