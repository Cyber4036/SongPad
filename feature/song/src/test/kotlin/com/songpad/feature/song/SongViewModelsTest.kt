package com.songpad.feature.song

import com.google.common.truth.Truth.assertThat
import com.songpad.core.audio.recovery.AudioRecoveryManager
import com.songpad.core.data.testing.FakeAudioRecorderEngine
import com.songpad.core.data.testing.FakeLyricsRepository
import com.songpad.core.data.testing.FakeMidiCaptureEngine
import com.songpad.core.data.testing.FakeNoteRepository
import com.songpad.core.data.testing.FakeNudgeRepository
import com.songpad.core.data.testing.FakePlaybackController
import com.songpad.core.data.testing.FakeSearchEngine
import com.songpad.core.data.testing.FakeSettingsRepository
import com.songpad.core.data.testing.FakeSongRepository
import com.songpad.core.data.testing.FakeStorageProbe
import com.songpad.core.data.testing.FakeTakeRepository
import com.songpad.core.data.testing.FakeTranscodeScheduler
import com.songpad.core.data.testing.InMemoryStore
import com.songpad.core.model.audio.PlaybackSource
import com.songpad.core.model.lyrics.SectionTag
import com.songpad.core.model.logging.Logger
import com.songpad.core.model.nudge.NudgeCandidate
import com.songpad.core.model.nudge.NudgeKind
import com.songpad.core.model.song.SongFilter
import com.songpad.core.model.song.SongStatus
import com.songpad.core.model.state.QualityDisclosureState
import com.songpad.core.model.take.AudioFormat
import com.songpad.core.model.take.CapturedAudio
import com.songpad.core.model.take.OrphanedTake
import com.songpad.core.model.take.QualityMode
import com.songpad.core.model.take.TakeDraft
import com.songpad.core.model.take.TakePaths
import com.songpad.core.model.take.TakeType
import com.songpad.core.model.usecase.AssignLyricsToSongUseCase
import com.songpad.core.model.usecase.AssignTakeToSongUseCase
import com.songpad.core.model.usecase.CreateSongFromLyricsUseCase
import com.songpad.core.model.usecase.CreateSongFromTakeUseCase
import com.songpad.core.model.usecase.DiscardRecordingUseCase
import com.songpad.core.model.usecase.FinalizeTakeUseCase
import com.songpad.core.model.usecase.RecoverTakeUseCase
import com.songpad.core.model.usecase.RenameTakeUseCase
import com.songpad.core.model.usecase.StartRecordingUseCase
import com.songpad.feature.song.detail.LyricsState
import com.songpad.feature.song.detail.NotesState
import com.songpad.feature.song.detail.SongDetailDialog
import com.songpad.feature.song.detail.SongDetailState
import com.songpad.feature.song.detail.SongDetailTab
import com.songpad.feature.song.detail.SongDetailViewModel
import com.songpad.feature.song.detail.TakeFilter
import com.songpad.feature.song.detail.TakeListState
import com.songpad.feature.song.library.LibraryFilter
import com.songpad.feature.song.library.LibrarySheet
import com.songpad.feature.song.library.LibrarySortOrder
import com.songpad.feature.song.library.LibraryState
import com.songpad.feature.song.library.LibraryViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class SongViewModelsTest {
    private val dispatcher = StandardTestDispatcher()
    private val store = InMemoryStore()
    private val songs = FakeSongRepository(store)
    private val takes = FakeTakeRepository(store)
    private val lyrics = FakeLyricsRepository(store)
    private val notes = FakeNoteRepository(store)
    private val nudges = FakeNudgeRepository(store)
    private val settings = FakeSettingsRepository()
    private val playback = FakePlaybackController()
    private val engine = FakeAudioRecorderEngine()
    private val midi = FakeMidiCaptureEngine()
    private val transcodes = FakeTranscodeScheduler()
    private val storage = FakeStorageProbe()
    private val search = FakeSearchEngine(store)

    @Before fun setUp() { Dispatchers.setMain(dispatcher) }
    @After fun tearDown() { Dispatchers.resetMain() }

    private fun library() = LibraryViewModel(
        songs, takes, settings, CreateSongFromTakeUseCase(songs), AssignTakeToSongUseCase(takes, songs),
        AudioRecoveryManager(takes), RecoverTakeUseCase(takes, transcodes, store.clock), playback, { FloatArray(0) }, Logger.Noop, search,
        lyrics, CreateSongFromLyricsUseCase(songs, lyrics), AssignLyricsToSongUseCase(lyrics, songs), nudges,
    )
    private fun detail() = SongDetailViewModel(
        songs, takes, lyrics, notes, playback, RenameTakeUseCase(takes),
        StartRecordingUseCase(engine, settings, store.ids, store.clock, storage),
        FinalizeTakeUseCase(engine, midi, takes, settings, transcodes),
        DiscardRecordingUseCase(engine, midi),
        { FloatArray(0) }, Logger.Noop,
    )

    private suspend fun commitTake(songId: String?, name: String = "Take", newSong: String? = null, type: TakeType = TakeType.VOICE) = takes.commit(
        TakeDraft(store.ids.newId(), name, type, songId, newSong, CapturedAudio("x", TakePaths.pcm("x"), 48_000L * 10, AudioFormat.bytesForFrames(48_000L * 10), null), null, QualityMode.STANDARD),
    ).getOrThrow()

    private fun TestScope.subscribe(vararg flows: kotlinx.coroutines.flow.Flow<*>): List<Job> =
        flows.map { f -> backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { f.collect { } } }

    @Test
    fun `library - empty, then populated with unassigned takes and filter pills`() = runTest(dispatcher) {
        val vm = library()
        subscribe(vm.state)
        advanceUntilIdle()
        assertThat(vm.state.value).isInstanceOf(LibraryState.EmptyLibrary::class.java)

        val song = songs.create("Midnight Riff").getOrThrow()
        songs.setStatus(song.id, SongStatus.FINISHED)
        val orphan = commitTake(null, "Loose idea")
        advanceUntilIdle()
        val populated = vm.state.value as LibraryState.Populated
        assertThat(populated.songs.map { it.name }).containsExactly("Midnight Riff")
        assertThat(populated.unassignedTakes.map { it.id }).containsExactly(orphan.id)

        vm.setFilter(SongFilter.ONGOING); advanceUntilIdle()
        val filtered = vm.state.value as LibraryState.Filtered
        assertThat(filtered.songs).isEmpty()
        vm.setFilter(SongFilter.FINISHED); advanceUntilIdle()
        assertThat((vm.state.value as LibraryState.Filtered).songs.map { it.id }).containsExactly(song.id)
    }

    @Test
    fun `library - first-save disclosure shows once a take exists and hides on dismiss`() = runTest(dispatcher) {
        val vm = library()
        subscribe(vm.state)
        commitTake(null, "Idea"); advanceUntilIdle()
        assertThat(vm.state.value.disclosure).isEqualTo(QualityDisclosureState.Hidden)
        settings.markFirstTakeSaved(); advanceUntilIdle()
        assertThat(vm.state.value.disclosure).isEqualTo(QualityDisclosureState.FirstSaveDisclosure("Standard"))
        vm.dismissDisclosure(); advanceUntilIdle()
        assertThat(vm.state.value.disclosure).isEqualTo(QualityDisclosureState.Hidden)
    }

    @Test
    fun `library - first-save disclosure suppressed when Lossless already chosen`() = runTest(dispatcher) {
        val vm = library()
        subscribe(vm.state)
        settings.setQualityMode(QualityMode.LOSSLESS)
        settings.markFirstTakeSaved(); advanceUntilIdle()
        // §21.3 #1 final decision: nothing to disclose when the user already picked the higher-quality option.
        assertThat(vm.state.value.disclosure).isEqualTo(QualityDisclosureState.Hidden)
    }

    @Test
    fun `library - recovery banner keep and discard flows`() = runTest(dispatcher) {
        val recoveryManager = AudioRecoveryManager(takes)
        val vm = LibraryViewModel(
            songs, takes, settings, CreateSongFromTakeUseCase(songs), AssignTakeToSongUseCase(takes, songs),
            recoveryManager, RecoverTakeUseCase(takes, transcodes, store.clock), playback, { FloatArray(0) }, Logger.Noop, search,
            lyrics, CreateSongFromLyricsUseCase(songs, lyrics), AssignLyricsToSongUseCase(lyrics, songs), nudges,
        )
        subscribe(vm.state, vm.recoveryState)
        val real = OrphanedTake("orphan-1", TakePaths.pcm("orphan-1") + ".tmp", AudioFormat.BYTES_PER_MS * 5_000L, hasDbRow = false, hasEventsLog = true, songId = null)
        val noise = OrphanedTake("orphan-2", TakePaths.pcm("orphan-2") + ".tmp", 10L, hasDbRow = false, hasEventsLog = true, songId = null)
        takes.orphans += listOf(real, noise)
        recoveryManager.scanOnce(); advanceUntilIdle()
        val prompt = vm.recoveryState.value as AudioRecoveryManager.RecoveryState.Prompt
        assertThat(prompt.orphans).hasSize(2)

        vm.keepRecovered(); advanceUntilIdle()
        val restored = vm.recoveryState.value as AudioRecoveryManager.RecoveryState.Restored
        assertThat(restored.takeIds).hasSize(1) // only the non-noise orphan becomes a kept take
        assertThat(takes.getTake(restored.takeIds.single())!!.name).startsWith("Recovered take (")
        vm.dismissRecovered()
        assertThat(vm.recoveryState.value).isEqualTo(AudioRecoveryManager.RecoveryState.None)

        // Discard asks for confirmation before it actually deletes anything.
        val second = OrphanedTake("orphan-3", TakePaths.pcm("orphan-3") + ".tmp", AudioFormat.BYTES_PER_MS * 3_000L, hasDbRow = false, hasEventsLog = true, songId = null)
        recoveryManager.set(AudioRecoveryManager.RecoveryState.Prompt(listOf(second)))
        vm.requestDiscardRecovered()
        assertThat(vm.recoveryState.value).isInstanceOf(AudioRecoveryManager.RecoveryState.DiscardConfirm::class.java)
        vm.cancelDiscardRecovered()
        assertThat(vm.recoveryState.value).isInstanceOf(AudioRecoveryManager.RecoveryState.Prompt::class.java)
        vm.requestDiscardRecovered()
        vm.confirmDiscardRecovered(); advanceUntilIdle()
        assertThat(vm.recoveryState.value).isEqualTo(AudioRecoveryManager.RecoveryState.None)
    }

    @Test
    fun `library - add unassigned take to a new song and to an existing song`() = runTest(dispatcher) {
        val vm = library()
        subscribe(vm.state)
        val a = commitTake(null, "A"); val b = commitTake(null, "B")
        var created: String? = null
        vm.createSongForTake("Fresh", a.id) { created = it }; advanceUntilIdle()
        assertThat(created).isNotNull()
        assertThat(takes.getTake(a.id)!!.songId).isEqualTo(created)
        vm.assignTake(b.id, created!!); advanceUntilIdle()
        assertThat(takes.getTake(b.id)!!.songId).isEqualTo(created)
        assertThat((vm.state.value as LibraryState.Populated).unassignedTakes).isEmpty()
    }

    @Test
    fun `library - standalone lyrics populate library and can be assigned to a new or existing song`() = runTest(dispatcher) {
        val vm = library()
        subscribe(vm.state)
        val doc1 = lyrics.createStandalone().getOrThrow()
        lyrics.updateSectionText(doc1.sections.single().id, "Midnight train hook").getOrThrow()
        val doc2 = lyrics.createStandalone().getOrThrow()
        lyrics.updateSectionText(doc2.sections.single().id, "Second verse line").getOrThrow()
        advanceUntilIdle()

        val populated = vm.state.value as LibraryState.Populated
        assertThat(populated.unassignedLyrics.map { it.name }).containsExactly("Lyric 1", "Lyric 2")

        var createdSongId: String? = null
        vm.createSongForLyrics("Train Song", doc1.id) { createdSongId = it }; advanceUntilIdle()
        assertThat(createdSongId).isNotNull()
        assertThat((vm.state.value as LibraryState.Populated).unassignedLyrics.map { it.id }).containsExactly(doc2.id)

        vm.assignLyrics(doc2.id, createdSongId!!); advanceUntilIdle()
        assertThat((vm.state.value as LibraryState.Populated).unassignedLyrics).isEmpty()
        assertThat(lyrics.observeDocument(createdSongId).first()!!.sections.map { it.bodyText })
            .containsExactly("Midnight train hook", "Second verse line").inOrder()
    }

    @Test
    fun `detail - takes tab states, play through the single controller, filter pills and delete releases player`() = runTest(dispatcher) {
        val song = songs.create("Song").getOrThrow()
        val vm = detail()
        subscribe(vm.state)
        vm.bind(song.id); advanceUntilIdle()
        var loaded = vm.state.value as SongDetailState.Loaded
        assertThat(loaded.takes).isInstanceOf(TakeListState.Empty::class.java)

        val take = commitTake(song.id, "Verse idea"); advanceUntilIdle()
        loaded = vm.state.value as SongDetailState.Loaded
        assertThat(loaded.takes).isInstanceOf(TakeListState.Transcoding::class.java) // TRANSCODING but playable
        takes.markTranscoded(take.id, TakePaths.m4a(take.id), AudioFormat.MIME_M4A, 1000); advanceUntilIdle()
        assertThat((vm.state.value as SongDetailState.Loaded).takes).isInstanceOf(TakeListState.Populated::class.java)

        val t = takes.getTake(take.id)!!
        vm.play(t); advanceUntilIdle()
        assertThat(playback.played.single()).isEqualTo(PlaybackSource.CommittedTake(t.id, TakePaths.m4a(t.id), AudioFormat.MIME_M4A))
        loaded = vm.state.value as SongDetailState.Loaded
        assertThat(loaded.takes).isInstanceOf(TakeListState.Playing::class.java)
        assertThat(loaded.nowPlaying!!.isPlaying).isTrue()

        vm.setTakeFilter(TakeFilter.PIANO); advanceUntilIdle()
        assertThat((vm.state.value as SongDetailState.Loaded).takes).isEqualTo(TakeListState.Empty(TakeFilter.PIANO))
        vm.setTakeFilter(TakeFilter.ALL)

        vm.deleteTake(t.id); advanceUntilIdle()
        assertThat(playback.state.value).isEqualTo(com.songpad.core.model.audio.PlaybackState.Idle)
        assertThat((vm.state.value as SongDetailState.Loaded).takes).isInstanceOf(TakeListState.Empty::class.java)
    }

    @Test
    fun `detail - lyrics empty, insert sections with numbering, autosave, notes validation`() = runTest(dispatcher) {
        val song = songs.create("Song").getOrThrow()
        val vm = detail()
        subscribe(vm.state)
        vm.bind(song.id); advanceUntilIdle()
        assertThat((vm.state.value as SongDetailState.Loaded).lyrics).isEqualTo(LyricsState.Empty)

        vm.beginInsertSection(null); advanceUntilIdle()
        assertThat((vm.state.value as SongDetailState.Loaded).lyrics).isInstanceOf(LyricsState.SectionInserting::class.java)
        vm.insertSection(SectionTag.VERSE); advanceUntilIdle()
        vm.insertSection(SectionTag.CHORUS); advanceUntilIdle()
        vm.insertSection(SectionTag.VERSE); advanceUntilIdle()
        val doc = (lyrics.observeDocument(song.id).first())!!
        assertThat(doc.sections.sortedBy { it.sortOrder }.map { it.displayLabel }).containsExactly("Verse 1", "Chorus", "Verse 2").inOrder()

        val verse = doc.sections.first()
        vm.editSection(verse.id, "Under the streetlight"); advanceUntilIdle()
        assertThat((vm.state.value as SongDetailState.Loaded).lyrics).isInstanceOf(LyricsState.Autosaved::class.java)
        assertThat(lyrics.observeDocument(song.id).first()!!.sections.first { it.id == verse.id }.bodyText).isEqualTo("Under the streetlight")

        vm.composeNote("   "); vm.saveNote(); advanceUntilIdle()
        assertThat((vm.state.value as SongDetailState.Loaded).notes).isInstanceOf(NotesState.InvalidEmpty::class.java)
        vm.composeNote("Try @Chorus louder"); vm.saveNote(); advanceUntilIdle()
        val ns = (vm.state.value as SongDetailState.Loaded).notes
        assertThat(ns).isInstanceOf(NotesState.Saved::class.java)
        val savedNote = ns.notes.single()
        assertThat(savedNote.bodyText).isEqualTo("Try @Chorus louder")
        assertThat(savedNote.sectionRefId).isEqualTo(doc.sections.first { it.displayLabel == "Chorus" }.id)
        assertThat((vm.state.value as SongDetailState.Loaded).activity).hasSize(2) // section edit + note, newest first

        // Editing only ever changes text — update() is bodyText-only, so mentioning a *different* section here
        // must NOT move sectionRefId; if it did, editing would be silently re-deriving refs it isn't supposed to.
        vm.composeNote(savedNote.bodyText, savedNote.id)
        vm.updateDraftText("Actually try @Verse 1 instead")
        vm.saveNote(); advanceUntilIdle()
        val edited = (vm.state.value as SongDetailState.Loaded).notes.notes.single()
        assertThat(edited.bodyText).isEqualTo("Actually try @Verse 1 instead")
        assertThat(edited.sectionRefId).isEqualTo(savedNote.sectionRefId) // still Chorus, not re-resolved to Verse 1
    }

    @Test
    fun `detail - lyrics edit persists immediately to local draft state before debounce and survives process interruption`() = runTest(dispatcher) {
        val song = songs.create("Draft Song").getOrThrow()
        val vm = detail()
        subscribe(vm.state)
        vm.bind(song.id); advanceUntilIdle()

        vm.insertSection(SectionTag.VERSE); advanceUntilIdle()
        val sectionId = lyrics.observeDocument(song.id).first()!!.sections.single().id

        // Type lyrics WITHOUT advancing the 400ms debounce timer (simulating keystrokes right before process death)
        vm.editSection(sectionId, "Caught in the rain")
        assertThat(lyrics.getSectionDraft(sectionId)).isEqualTo("Caught in the rain")
        assertThat(lyrics.observeDocument(song.id).first()!!.sections.single().bodyText).isEqualTo("Caught in the rain")

        // Simulate a new ViewModel created after process restart and verify the local draft is recovered and flushed
        val restartedVm = detail()
        subscribe(restartedVm.state)
        restartedVm.bind(song.id); advanceUntilIdle()
        val recoveredDoc = (restartedVm.state.value as SongDetailState.Loaded).lyrics
        val bodyText = when (recoveredDoc) {
            is LyricsState.Editing -> recoveredDoc.document.sections.single().bodyText
            is LyricsState.Autosaved -> recoveredDoc.document.sections.single().bodyText
            else -> ""
        }
        assertThat(bodyText).isEqualTo("Caught in the rain")
        assertThat(lyrics.getSectionDraft(sectionId)).isNull() // Flushed to canonical store
    }

    @Test
    fun `detail - notes attach photo and record voice`() = runTest(dispatcher) {
        val song = songs.create("Song").getOrThrow()
        val vm = detail()
        subscribe(vm.state)
        vm.bind(song.id); advanceUntilIdle()

        // "+" media attach: Composing -> MediaAttached, save carries mediaUri through.
        vm.composeNote("A photo of the chords")
        vm.attachMedia("content://media/1"); advanceUntilIdle()
        assertThat((vm.state.value as SongDetailState.Loaded).notes).isInstanceOf(NotesState.MediaAttached::class.java)
        vm.saveNote(); advanceUntilIdle()
        val withPhoto = (vm.state.value as SongDetailState.Loaded).notes.notes.single()
        assertThat(withPhoto.mediaUri).isEqualTo("content://media/1")

        // Microphone action: Composing -> VoiceRecording -> stop commits a VOICE take and auto-saves the note.
        vm.composeNote("Rough idea")
        vm.beginVoiceNote(); advanceUntilIdle()
        assertThat((vm.state.value as SongDetailState.Loaded).notes).isInstanceOf(NotesState.VoiceRecording::class.java)
        engine.simulateFrames(48_000L * 5)
        vm.stopVoiceNote(); advanceUntilIdle()
        val ns = (vm.state.value as SongDetailState.Loaded).notes
        assertThat(ns).isInstanceOf(NotesState.Saved::class.java)
        val voiceNote = ns.notes.first { it.bodyText == "Rough idea" }
        assertThat(voiceNote.voiceTakeId).isNotNull()
        assertThat(takes.observeForSong(song.id).first().any { it.id == voiceNote.voiceTakeId && it.type == TakeType.VOICE }).isTrue()

        // Cancelling a recording discards the take and returns to composing with the typed text intact.
        vm.composeNote("Discard me")
        vm.beginVoiceNote(); advanceUntilIdle()
        vm.cancelVoiceNote(); advanceUntilIdle()
        assertThat((vm.state.value as SongDetailState.Loaded).notes).isInstanceOf(NotesState.Composing::class.java)
    }

    @Test
    fun `detail - finish and archive are reversible and delete navigates to library`() = runTest(dispatcher) {
        val song = songs.create("Song").getOrThrow()
        val vm = detail()
        subscribe(vm.state)
        val navs = mutableListOf<Unit>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { vm.navigateToLibrary.collect { navs += it } }
        vm.bind(song.id); advanceUntilIdle()
        vm.toggleFinished(); advanceUntilIdle()
        assertThat(songs.getSong(song.id)!!.status).isEqualTo(SongStatus.FINISHED)
        vm.toggleFinished(); advanceUntilIdle()
        assertThat(songs.getSong(song.id)!!.status).isEqualTo(SongStatus.ONGOING)
        vm.toggleArchived(); advanceUntilIdle()
        assertThat(songs.getSong(song.id)!!.status).isEqualTo(SongStatus.ARCHIVED)
        vm.deleteSong(); advanceUntilIdle()
        assertThat(navs).hasSize(1)
        assertThat(vm.state.value).isEqualTo(SongDetailState.NotFound)
    }

    @Test
    fun `detail - move take moves take to target song and closes dialog`() = runTest(dispatcher) {
        val song1 = songs.create("Song 1").getOrThrow()
        val song2 = songs.create("Song 2").getOrThrow()
        val take = commitTake(song1.id, "Take 1")
        val vm = detail()
        subscribe(vm.state, vm.dialog)
        vm.bind(song1.id); advanceUntilIdle()

        vm.openMoveTakeDialog(take); advanceUntilIdle()
        val dialog = vm.dialog.value as SongDetailDialog.MoveTake
        assertThat(dialog.songs.map { it.id }).containsExactly(song2.id)

        vm.moveTake(take.id, song2.id); advanceUntilIdle()
        assertThat(takes.getTake(take.id)!!.songId).isEqualTo(song2.id)
        assertThat(vm.dialog.value).isEqualTo(SongDetailDialog.None)
    }

    @Test
    fun `detail - take selection mode selects multiple takes and batch deletes while stopping playback`() = runTest(dispatcher) {
        val song = songs.create("Batch Song").getOrThrow()
        val t1 = commitTake(song.id, "Voice 1", type = TakeType.VOICE)
        val t2 = commitTake(song.id, "Voice 2", type = TakeType.VOICE)
        val t3 = commitTake(song.id, "Piano 1", type = TakeType.PIANO)
        val vm = detail()
        subscribe(vm.state, vm.dialog)
        vm.bind(song.id); advanceUntilIdle()

        vm.play(t2); advanceUntilIdle()
        assertThat(playback.state.value).isInstanceOf(com.songpad.core.model.audio.PlaybackState.Playing::class.java)

        vm.enterTakeSelectionMode(t1.id); advanceUntilIdle()
        var loaded = vm.state.value as SongDetailState.Loaded
        assertThat(loaded.tab).isEqualTo(SongDetailTab.TAKES)
        assertThat(loaded.isTakeSelectionMode).isTrue()
        assertThat(loaded.selectedTakeIds).containsExactly(t1.id)

        vm.toggleTakeSelection(t2.id); advanceUntilIdle()
        loaded = vm.state.value as SongDetailState.Loaded
        assertThat(loaded.selectedTakeIds).containsExactly(t1.id, t2.id)

        vm.selectAllVisibleTakes(); advanceUntilIdle()
        assertThat((vm.state.value as SongDetailState.Loaded).selectedTakeIds).containsExactly(t1.id, t2.id, t3.id)

        vm.selectAllVisibleTakes(); advanceUntilIdle()
        assertThat((vm.state.value as SongDetailState.Loaded).selectedTakeIds).isEmpty()

        vm.toggleTakeSelection(t1.id)
        vm.toggleTakeSelection(t2.id)
        advanceUntilIdle()

        vm.requestDeleteSelectedTakes(); advanceUntilIdle()
        val confirm = vm.dialog.value as SongDetailDialog.ConfirmDeleteTakes
        assertThat(confirm.takes.map { it.id }).containsExactly(t1.id, t2.id)

        vm.confirmDeleteSelectedTakes(); advanceUntilIdle()
        assertThat(vm.dialog.value).isEqualTo(SongDetailDialog.None)
        assertThat(playback.state.value).isEqualTo(com.songpad.core.model.audio.PlaybackState.Idle)
        assertThat(takes.getTake(t1.id)).isNull()
        assertThat(takes.getTake(t2.id)).isNull()
        assertThat(takes.getTake(t3.id)).isNotNull()

        loaded = vm.state.value as SongDetailState.Loaded
        assertThat(loaded.isTakeSelectionMode).isFalse()
        assertThat(loaded.selectedTakeIds).isEmpty()

        // Switching away from Takes exits selection mode cleanly.
        vm.enterTakeSelectionMode(t3.id); advanceUntilIdle()
        assertThat((vm.state.value as SongDetailState.Loaded).isTakeSelectionMode).isTrue()
        vm.selectTab(SongDetailTab.HOME); advanceUntilIdle()
        assertThat((vm.state.value as SongDetailState.Loaded).isTakeSelectionMode).isFalse()
    }

    @Test
    fun `library - unfiled take selection mode selects multiple takes and batch deletes`() = runTest(dispatcher) {
        val u1 = commitTake(null, "Unfiled 1", type = TakeType.VOICE)
        val u2 = commitTake(null, "Unfiled 2", type = TakeType.VOICE)
        val u3 = commitTake(null, "Unfiled 3", type = TakeType.PIANO)
        val vm = library()
        subscribe(vm.state, vm.sheet)
        advanceUntilIdle()

        vm.play(u1); advanceUntilIdle()
        assertThat(playback.state.value).isInstanceOf(com.songpad.core.model.audio.PlaybackState.Playing::class.java)

        vm.enterTakeSelectionMode(u1.id); advanceUntilIdle()
        var populated = vm.state.value as LibraryState.Populated
        assertThat(populated.isTakeSelectionMode).isTrue()
        assertThat(populated.selectedTakeIds).containsExactly(u1.id)

        vm.toggleTakeSelection(u2.id); advanceUntilIdle()
        assertThat((vm.state.value as LibraryState.Populated).selectedTakeIds).containsExactly(u1.id, u2.id)

        vm.selectAllUnfiledTakes(); advanceUntilIdle()
        assertThat((vm.state.value as LibraryState.Populated).selectedTakeIds).containsExactly(u1.id, u2.id, u3.id)

        vm.selectAllUnfiledTakes(); advanceUntilIdle()
        assertThat((vm.state.value as LibraryState.Populated).selectedTakeIds).isEmpty()

        vm.toggleTakeSelection(u1.id)
        vm.toggleTakeSelection(u3.id)
        advanceUntilIdle()

        vm.requestDeleteSelectedTakes(); advanceUntilIdle()
        val confirm = vm.sheet.value as LibrarySheet.ConfirmDeleteTakes
        assertThat(confirm.takes.map { it.id }).containsExactly(u1.id, u3.id)

        vm.confirmDeleteSelectedTakes(); advanceUntilIdle()
        assertThat(vm.sheet.value).isEqualTo(LibrarySheet.None)
        assertThat(playback.state.value).isEqualTo(com.songpad.core.model.audio.PlaybackState.Idle)
        assertThat(takes.getTake(u1.id)).isNull()
        assertThat(takes.getTake(u3.id)).isNull()
        assertThat(takes.getTake(u2.id)).isNotNull()

        populated = vm.state.value as LibraryState.Populated
        assertThat(populated.isTakeSelectionMode).isFalse()
        assertThat(populated.unassignedTakes.map { it.id }).containsExactly(u2.id)
    }

    @Test
    fun `library - sort options reorder songs and reminders filter isolates active reminders`() = runTest(dispatcher) {
        val alpha = songs.create("Zebra Song").getOrThrow()
        store.clock.advance(1_000L)
        val beta = songs.create("Alpha Song").getOrThrow()
        store.clock.advance(1_000L)
        val gamma = songs.create("Middle Song").getOrThrow()
        // Update Zebra most recently so LAST_UPDATED != DATE_CREATED != TITLE_AZ
        store.clock.advance(1_000L)
        songs.toggleFavorite(alpha.id).getOrThrow()

        nudges.record(
            NudgeCandidate(NudgeKind.USER_REMINDER, beta.id, null, beta.name),
            title = "Reminder for Alpha",
            body = "Check chorus",
        ).getOrThrow()

        val vm = library()
        subscribe(vm.state, vm.sheet)
        advanceUntilIdle()

        // Default sort is LAST_UPDATED
        val initial = vm.state.value as LibraryState.Populated
        assertThat(initial.sortOrder).isEqualTo(LibrarySortOrder.LAST_UPDATED)
        assertThat(initial.songs.map { it.id }).containsExactly(alpha.id, gamma.id, beta.id).inOrder()
        assertThat(initial.activeReminderSongIds).containsExactly(beta.id)

        // Sort sheet opens and switches to DATE_CREATED
        vm.openSortSheet()
        assertThat(vm.sheet.value).isEqualTo(LibrarySheet.SortOptions)
        vm.setSortOrder(LibrarySortOrder.DATE_CREATED); advanceUntilIdle()
        assertThat(vm.sheet.value).isEqualTo(LibrarySheet.None)
        assertThat((vm.state.value as LibraryState.Populated).songs.map { it.id })
            .containsExactly(gamma.id, beta.id, alpha.id).inOrder()

        // Sort switches to TITLE_AZ
        vm.setSortOrder(LibrarySortOrder.TITLE_AZ); advanceUntilIdle()
        assertThat((vm.state.value as LibraryState.Populated).songs.map { it.name })
            .containsExactly("Alpha Song", "Middle Song", "Zebra Song").inOrder()

        // Reminders filter shows only songs with unread active USER_REMINDER
        vm.setFilter(LibraryFilter.REMINDERS); advanceUntilIdle()
        val filtered = vm.state.value as LibraryState.Filtered
        assertThat(filtered.filter).isEqualTo(LibraryFilter.REMINDERS)
        assertThat(filtered.songs.map { it.id }).containsExactly(beta.id)
    }
}
