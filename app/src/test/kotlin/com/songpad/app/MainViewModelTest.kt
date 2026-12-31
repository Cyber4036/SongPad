package com.songpad.app

import com.google.common.truth.Truth.assertThat
import com.songpad.app.importing.DestinationMode
import com.songpad.app.navigation.DeepLinkResolver
import com.songpad.app.navigation.LibraryKey
import com.songpad.app.navigation.SongDetailKey
import com.songpad.core.data.testing.FakeClock
import com.songpad.core.data.testing.FakeNudgeRepository
import com.songpad.core.data.testing.FakeSettingsRepository
import com.songpad.core.data.testing.FakeSongRepository
import com.songpad.core.data.testing.FakeTakeRepository
import com.songpad.core.data.testing.InMemoryStore
import com.songpad.core.model.export.ImportDestination
import com.songpad.core.model.export.ImportFileKind
import com.songpad.core.model.export.ImportResult
import com.songpad.core.model.export.SongPadImporter
import com.songpad.core.model.export.StagedImportItem
import com.songpad.core.model.nudge.ReminderItem
import com.songpad.core.model.nudge.ReminderScheduler
import com.songpad.core.model.take.AudioFormat
import com.songpad.core.model.take.CapturedAudio
import com.songpad.core.model.take.QualityMode
import com.songpad.core.model.take.TakeDraft
import com.songpad.core.model.take.TakePaths
import com.songpad.core.model.take.TakeType
import com.songpad.feature.song.detail.SongDetailTab
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Before
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.InputStream

/** Wave 4 + Unified Import: tests deep link resolution, theme seeding, and multi-file staged import batching. */
@OptIn(ExperimentalCoroutinesApi::class)
class MainViewModelTest {
    private val dispatcher = StandardTestDispatcher()
    private val store = InMemoryStore()
    private val songs = FakeSongRepository(store)
    private val takes = FakeTakeRepository(store)
    private val nudges = FakeNudgeRepository(store)
    private val clock = FakeClock()
    private val noOpScheduler = object : ReminderScheduler {
        override fun schedule(reminder: ReminderItem) = Unit
        override fun cancel(reminderId: String) = Unit
        override fun cancelForTarget(songId: String?, takeId: String?) = Unit
    }

    private class FakeImporter : SongPadImporter {
        var nextId = 1
        val committed = mutableListOf<Pair<StagedImportItem, ImportDestination>>()
        val discarded = mutableListOf<String>()

        override suspend fun importFromStream(
            displayName: String,
            mimeType: String?,
            targetSongId: String?,
            openStream: () -> InputStream?,
        ): Result<ImportResult> = Result.success(ImportResult.TakeImported("t1", displayName, targetSongId, 2_000L))

        override suspend fun stageImportStream(
            displayName: String,
            mimeType: String?,
            openStream: () -> InputStream?,
        ): Result<StagedImportItem> {
            val id = "stage-${nextId++}"
            return Result.success(
                StagedImportItem(
                    id = id,
                    stagedPath = "/tmp/$id",
                    displayName = displayName,
                    mimeType = mimeType,
                    kind = ImportFileKind.AUDIO,
                    byteSize = 4096L,
                    contentHash = "hash-$id",
                    durationMs = 5_000L,
                    suggestedTitle = displayName.substringBeforeLast('.'),
                ),
            )
        }

        override suspend fun commitStagedImport(
            item: StagedImportItem,
            destination: ImportDestination,
        ): Result<ImportResult> {
            committed += item to destination
            val songId = when (destination) {
                ImportDestination.Unfiled -> null
                is ImportDestination.ExistingSong -> destination.songId
                is ImportDestination.NewSong -> "created-song-1"
            }
            return Result.success(ImportResult.TakeImported("take-${item.id}", item.suggestedTitle, songId, item.durationMs))
        }

        override fun discardStagedImport(item: StagedImportItem) {
            discarded += item.id
        }
    }

    private val fakeImporter = FakeImporter()

    @Before fun setUp() { Dispatchers.setMain(dispatcher) }
    @After fun tearDown() { Dispatchers.resetMain() }

    private fun vm(settings: FakeSettingsRepository = FakeSettingsRepository()) =
        MainViewModel(settings, DeepLinkResolver(songs, takes), nudges, noOpScheduler, clock, songs, fakeImporter)

    @Test
    fun `opening a take nudge lands on its song's Takes tab, scrolled to that take`() = runTest(dispatcher) {
        val song = songs.create("Midnight Riff").getOrThrow()
        val take = takes.commit(
            TakeDraft(
                store.ids.newId(), "Take 1", TakeType.VOICE, song.id, null,
                CapturedAudio("x", TakePaths.pcm("x"), 48_000L * 10, AudioFormat.bytesForFrames(48_000L * 10), null),
                null, QualityMode.STANDARD,
            ),
        ).getOrThrow()
        val vm = vm()
        val targets = mutableListOf<Any>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { vm.inAppTargets.collect { targets += it } }

        vm.openTake(take.id)
        advanceUntilIdle()

        assertThat(targets).containsExactly(SongDetailKey(song.id, SongDetailTab.TAKES.name, take.id))
    }

    @Test
    fun `opening a take nudge for a take that no longer exists falls back to Library`() = runTest(dispatcher) {
        val vm = vm()
        val targets = mutableListOf<Any>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { vm.inAppTargets.collect { targets += it } }

        vm.openTake("does-not-exist")
        advanceUntilIdle()

        assertThat(targets).containsExactly(LibraryKey)
    }

    @Test
    fun `themeVariant is seeded with persisted value on creation`() = runTest(dispatcher) {
        val settings = FakeSettingsRepository()
        settings.setThemeVariant("MELODY_DARK")
        val vm = vm(settings)
        assertThat(vm.themeVariant.value).isEqualTo("MELODY_DARK")
    }

    @Test
    fun `batch import into NewSong creates song once and reuses its id for remaining files`() = runTest(dispatcher) {
        val vm = vm()
        vm.stageSources(
            listOf(
                ImportInputSource("guitar_1.m4a", "audio/mp4") { ByteArrayInputStream(byteArrayOf(1, 2)) },
                ImportInputSource("vocal_2.m4a", "audio/mp4") { ByteArrayInputStream(byteArrayOf(3, 4)) },
            ),
        )
        advanceUntilIdle()
        assertThat(vm.importState.value.stagedItems).hasSize(2)

        vm.setImportDestinationMode(DestinationMode.NEW_SONG)
        vm.setImportNewSongName("Acoustic Demo")
        vm.commitStagedImports()
        advanceUntilIdle()

        assertThat(fakeImporter.committed).hasSize(2)
        assertThat(fakeImporter.committed[0].second).isEqualTo(ImportDestination.NewSong("Acoustic Demo"))
        assertThat(fakeImporter.committed[1].second).isEqualTo(ImportDestination.ExistingSong("created-song-1"))
        assertThat(vm.importState.value.completedSongId).isEqualTo("created-song-1")
        assertThat(vm.importState.value.completionTitle).isEqualTo("Imported 2 files")
    }

    @Test
    fun `removing and dismissing staged items cleans up temporary files`() = runTest(dispatcher) {
        val vm = vm()
        vm.stageSources(
            listOf(
                ImportInputSource("a.m4a", "audio/mp4") { ByteArrayInputStream(byteArrayOf(1)) },
                ImportInputSource("b.m4a", "audio/mp4") { ByteArrayInputStream(byteArrayOf(2)) },
            ),
        )
        advanceUntilIdle()
        val firstId = vm.importState.value.stagedItems.first().id
        vm.removeStagedItem(firstId)
        assertThat(fakeImporter.discarded).containsExactly(firstId)
        assertThat(vm.importState.value.stagedItems).hasSize(1)

        vm.dismissImportSheet()
        assertThat(fakeImporter.discarded).hasSize(2)
        assertThat(vm.importState.value.isOpen).isFalse()
    }
}
