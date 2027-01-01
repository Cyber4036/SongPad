import SongPadDataTesting
import SongPadModel
import XCTest
@testable import FeatureSong

final class LibraryStoreTests: XCTestCase {
    private struct TestEnv {
        let store = InMemoryStore()
        let songs: FakeSongRepository
        let takes: FakeTakeRepository
        let lyrics: FakeLyricsRepository
        let nudges: FakeNudgeRepository
        let settings = FakeSettingsRepository()
        let playback = FakePlaybackController()
        let transcodes = FakeTranscodeScheduler()
        let search: FakeSearchEngine
        let recovery = InMemoryRecoveryCoordinator()

        init() {
            self.songs = FakeSongRepository(store: store)
            self.takes = FakeTakeRepository(store: store)
            self.lyrics = FakeLyricsRepository(store: store)
            self.nudges = FakeNudgeRepository(store: store)
            self.search = FakeSearchEngine(store: store)
        }

        @MainActor
        func makeLibraryStore(customSettings: FakeSettingsRepository? = nil) -> LibraryStore {
            LibraryStore(
                songs: songs,
                takes: takes,
                settings: customSettings ?? settings,
                recoveryCoordinator: recovery,
                recoverTake: RecoverTakeUseCase(takes: takes, transcodes: transcodes, clock: store.clock),
                playback: playback,
                searchEngine: search,
                lyrics: lyrics,
                nudges: nudges
            )
        }

        func commitTake(songId: String?, name: String = "Take", type: TakeType = .voice) async throws -> Take {
            let draft = TakeDraft(
                takeId: store.ids.newId(),
                name: name,
                type: type,
                songId: songId,
                newSongName: nil,
                audio: CapturedAudio(takeId: "x", relativePath: TakePaths.pcm("x"), frames: 48_000 * 10, byteSize: AudioFormat.bytesForFrames(48_000 * 10), peaksPath: nil),
                midi: nil,
                qualityMode: .standard
            )
            return try await takes.commit(draft: draft).get()
        }
    }

    @MainActor
    func testEmptyThenPopulatedWithUnassignedTakesAndFilters() async throws {
        let env = TestEnv()
        let vm = env.makeLibraryStore()
        try await waitUntil {
            if case .emptyLibrary = vm.state { return true }
            return false
        }

        let song = try await env.songs.create(name: "Midnight Riff").get()
        try await env.songs.setStatus(songId: song.id, status: .finished).get()
        let orphan = try await env.commitTake(songId: nil, name: "Loose idea")

        try await waitUntil {
            if case .populated(let songs, let unassigned, _, _, _, _, _, _, _, _) = vm.state {
                return songs.map(\.name) == ["Midnight Riff"] && unassigned.map(\.id) == [orphan.id]
            }
            return false
        }

        vm.setFilter(.ongoing)
        try await waitUntil {
            if case .filtered(let filter, let songs, _, _, _, _, _, _, _, _, _) = vm.state {
                return filter == .ongoing && songs.isEmpty
            }
            return false
        }

        vm.setFilter(.finished)
        try await waitUntil {
            if case .filtered(let filter, let songs, _, _, _, _, _, _, _, _, _) = vm.state {
                return filter == .finished && songs.map(\.id) == [song.id]
            }
            return false
        }
    }

    @MainActor
    func testFirstSaveDisclosureLifecycleAndLosslessSuppression() async throws {
        let env = TestEnv()
        let vm = env.makeLibraryStore()
        _ = try await env.commitTake(songId: nil, name: "Idea")
        try await waitUntil { vm.state.disclosure == .hidden }

        await env.settings.markFirstTakeSaved()
        try await waitUntil { vm.state.disclosure == .firstSaveDisclosure(currentModeLabel: "Standard") }

        await vm.dismissDisclosure()
        try await waitUntil { vm.state.disclosure == .hidden }

        // Suppressed when Lossless is chosen
        let settings2 = FakeSettingsRepository()
        await settings2.setQualityMode(.lossless)
        await settings2.markFirstTakeSaved()
        let vm2 = env.makeLibraryStore(customSettings: settings2)
        try await waitUntil {
            if case .populated = vm2.state { return true }
            return false
        }
        XCTAssertEqual(vm2.state.disclosure, .hidden)
    }

    @MainActor
    func testRecoveryBannerKeepAndDiscardFlows() async throws {
        let env = TestEnv()
        let real = OrphanedTake(
            takeId: "orphan-1",
            relativePcmTmpPath: TakePaths.pcmTmp("orphan-1"),
            byteSize: AudioFormat.bytesPerMs * 5_000,
            hasDbRow: false,
            hasEventsLog: true,
            songId: nil
        )
        let noise = OrphanedTake(
            takeId: "orphan-2",
            relativePcmTmpPath: TakePaths.pcmTmp("orphan-2"),
            byteSize: 10,
            hasDbRow: false,
            hasEventsLog: true,
            songId: nil
        )
        env.recovery.setState(.prompt(orphans: [real, noise]))
        let vm = env.makeLibraryStore()
        try await waitUntil {
            if case .prompt(let orphans) = vm.recoveryState { return orphans.count == 2 }
            return false
        }

        await vm.keepRecovered()
        guard case .restored(let ids) = vm.recoveryState else {
            return XCTFail("Expected .restored state")
        }
        XCTAssertEqual(ids.count, 1)
        let recovered = await env.takes.getTake(takeId: ids[0])
        XCTAssertTrue(recovered?.name.hasPrefix("Recovered take (") == true)

        vm.dismissRecovered()
        XCTAssertEqual(vm.recoveryState, .none)

        let second = OrphanedTake(
            takeId: "orphan-3",
            relativePcmTmpPath: TakePaths.pcmTmp("orphan-3"),
            byteSize: AudioFormat.bytesPerMs * 3_000,
            hasDbRow: false,
            hasEventsLog: true,
            songId: nil
        )
        env.recovery.setState(.prompt(orphans: [second]))
        try await waitUntil {
            if case .prompt = vm.recoveryState { return true }
            return false
        }
        vm.requestDiscardRecovered()
        XCTAssertEqual(vm.recoveryState, .discardConfirm(orphans: [second]))
        vm.cancelDiscardRecovered()
        XCTAssertEqual(vm.recoveryState, .prompt(orphans: [second]))
        vm.requestDiscardRecovered()
        await vm.confirmDiscardRecovered()
        XCTAssertEqual(vm.recoveryState, .none)
    }

    @MainActor
    func testAssignUnassignedTakeToNewAndExistingSong() async throws {
        let env = TestEnv()
        let vm = env.makeLibraryStore()
        let a = try await env.commitTake(songId: nil, name: "A")
        let b = try await env.commitTake(songId: nil, name: "B")

        let createdSongId = await vm.createSongForTake(name: "Fresh", takeId: a.id)
        XCTAssertNotNil(createdSongId)
        let fetchedA = await env.takes.getTake(takeId: a.id)
        XCTAssertEqual(fetchedA?.songId, createdSongId)

        await vm.assignTake(takeId: b.id, songId: createdSongId!)
        let fetchedB = await env.takes.getTake(takeId: b.id)
        XCTAssertEqual(fetchedB?.songId, createdSongId)
        try await waitUntil { vm.state.unassignedTakes.isEmpty }
    }

    @MainActor
    func testStandaloneLyricsPopulateEditAssignToNewAndExistingSong() async throws {
        let env = TestEnv()
        let vm = env.makeLibraryStore()
        let doc1 = try await env.lyrics.createStandalone().get()
        try await env.lyrics.updateSectionText(sectionId: doc1.sections[0].id, bodyText: "Midnight train hook").get()
        let doc2 = try await env.lyrics.createStandalone().get()
        try await env.lyrics.updateSectionText(sectionId: doc2.sections[0].id, bodyText: "Second verse line").get()

        try await waitUntil { vm.state.unassignedLyrics.map(\.name) == ["Lyric 1", "Lyric 2"] }

        // Immediate draft write on standalone edit
        vm.editStandaloneSection(sectionId: doc1.sections[0].id, text: "Edited standalone")
        XCTAssertEqual(env.lyrics.getSectionDraft(sectionId: doc1.sections[0].id), "Edited standalone")

        let createdSongId = await vm.createSongForLyrics(name: "Train Song", documentId: doc1.id)
        XCTAssertNotNil(createdSongId)
        try await waitUntil { vm.state.unassignedLyrics.map(\.id) == [doc2.id] }

        await vm.assignLyrics(documentId: doc2.id, songId: createdSongId!)
        try await waitUntil { vm.state.unassignedLyrics.isEmpty }
        let merged = await env.lyrics.observeDocument(songId: createdSongId!).firstValue() ?? nil
        XCTAssertEqual(merged?.sections.map(\.bodyText), ["Edited standalone", "Second verse line"])
    }

    @MainActor
    func testUnfiledTakeSelectionModeBatchDeletesAndStopsPlayback() async throws {
        let env = TestEnv()
        let u1 = try await env.commitTake(songId: nil, name: "Unfiled 1", type: .voice)
        let u2 = try await env.commitTake(songId: nil, name: "Unfiled 2", type: .voice)
        let u3 = try await env.commitTake(songId: nil, name: "Unfiled 3", type: .piano)
        let vm = env.makeLibraryStore()
        try await waitUntil { vm.state.unassignedTakes.count == 3 }

        vm.play(u1)
        try await waitUntil {
            if case .playing = env.playback.currentState { return true }
            return false
        }

        vm.enterTakeSelectionMode(initialTakeId: u1.id)
        XCTAssertTrue(vm.state.isTakeSelectionMode)
        XCTAssertEqual(vm.state.selectedTakeIds, [u1.id])

        vm.toggleTakeSelection(u2.id)
        XCTAssertEqual(vm.state.selectedTakeIds, [u1.id, u2.id])

        vm.selectAllUnfiledTakes()
        XCTAssertEqual(vm.state.selectedTakeIds, [u1.id, u2.id, u3.id])

        vm.selectAllUnfiledTakes()
        XCTAssertEqual(vm.state.selectedTakeIds, [])

        vm.toggleTakeSelection(u1.id)
        vm.toggleTakeSelection(u3.id)
        vm.requestDeleteSelectedTakes()
        guard case .confirmDeleteTakes(let toDelete) = vm.sheet else {
            return XCTFail("Expected confirmDeleteTakes sheet")
        }
        XCTAssertEqual(Set(toDelete.map(\.id)), [u1.id, u3.id])

        await vm.confirmDeleteSelectedTakes()
        XCTAssertNil(vm.sheet)
        XCTAssertEqual(env.playback.currentState, .idle)
        let checkU1 = await env.takes.getTake(takeId: u1.id)
        let checkU3 = await env.takes.getTake(takeId: u3.id)
        let checkU2 = await env.takes.getTake(takeId: u2.id)
        XCTAssertNil(checkU1)
        XCTAssertNil(checkU3)
        XCTAssertNotNil(checkU2)
        try await waitUntil { !vm.state.isTakeSelectionMode && vm.state.unassignedTakes.map(\.id) == [u2.id] }
    }

    @MainActor
    func testSortOrdersAndRemindersFilterIncludeArchivedSongsWithActiveReminders() async throws {
        let env = TestEnv()
        let alpha = try await env.songs.create(name: "Zebra Song").get()
        env.store.clock.advance(by: 1_000)
        let beta = try await env.songs.create(name: "Alpha Song").get()
        env.store.clock.advance(by: 1_000)
        let gamma = try await env.songs.create(name: "Middle Song").get()
        env.store.clock.advance(by: 1_000)
        try await env.songs.toggleFavorite(songId: alpha.id).get()
        // Archive beta to confirm REMINDERS includes archived songs that have active reminders
        try await env.songs.setStatus(songId: beta.id, status: .archived).get()

        _ = try await env.nudges.record(
            candidate: NudgeCandidate(kind: .userReminder, targetSongId: beta.id, targetTakeId: nil, songName: beta.name),
            title: "Reminder for Alpha",
            body: "Check chorus"
        ).get()

        let vm = env.makeLibraryStore()
        try await waitUntil { vm.state.songs.count == 2 } // .all excludes archived beta

        // Sort sheet opens and switches orders
        vm.openSortSheet()
        XCTAssertEqual(vm.sheet, .sortOptions)
        vm.setSortOrder(.titleAZ)
        XCTAssertNil(vm.sheet)
        XCTAssertEqual(vm.state.songs.map(\.name), ["Middle Song", "Zebra Song"])

        vm.setSortOrder(.dateCreated)
        XCTAssertEqual(vm.state.songs.map(\.id), [gamma.id, alpha.id])

        // Reminders filter isolates beta even though beta is archived
        vm.setFilter(.reminders)
        try await waitUntil {
            vm.state.filter == .reminders && vm.state.songs.map(\.id) == [beta.id]
        }
    }

    @MainActor
    func testPlaybackTicksDoNotInvalidateLibraryStateAndDiscreteTransitionsDo() async throws {
        let env = TestEnv()
        let u1 = try await env.commitTake(songId: nil, name: "Unfiled 1", type: .voice)
        let u2 = try await env.commitTake(songId: nil, name: "Unfiled 2", type: .piano)
        let vm = env.makeLibraryStore()
        try await waitUntil { vm.state.unassignedTakes.count == 2 }

        XCTAssertTrue((vm.playbackController as AnyObject) === env.playback)

        vm.play(u1)
        try await waitUntil {
            vm.state.nowPlaying?.take.id == u1.id && vm.state.nowPlaying?.isPlaying == true
        }

        let invalidations = InvalidationCounter()
        withObservationTracking {
            _ = vm.state
        } onChange: {
            invalidations.increment()
        }

        env.playback.seekTo(positionMs: 100)
        env.playback.seekTo(positionMs: 200)
        env.playback.seekTo(positionMs: 300)
        env.playback.seekTo(positionMs: 500)
        try await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(invalidations.count, 0)
        if case .playing(let source, let pos, _) = vm.playbackController.currentState {
            XCTAssertEqual(source.takeId, u1.id)
            XCTAssertEqual(pos, 500)
        } else {
            XCTFail("Expected playing state on playbackController")
        }

        env.playback.pause()
        try await waitUntil { vm.state.nowPlaying?.isPlaying == false }
        XCTAssertGreaterThanOrEqual(invalidations.count, 1)

        let pausedInvalidations = InvalidationCounter()
        withObservationTracking {
            _ = vm.state
        } onChange: {
            pausedInvalidations.increment()
        }
        env.playback.seekTo(positionMs: 2_000)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(pausedInvalidations.count, 0)

        vm.play(u2)
        try await waitUntil {
            vm.state.nowPlaying?.take.id == u2.id && vm.state.nowPlaying?.isPlaying == true
        }

        env.playback.finish()
        try await waitUntil { vm.state.nowPlaying?.isPlaying == false }

        vm.dismissPlayer()
        try await waitUntil { vm.state.nowPlaying == nil }
    }
}

private final class InvalidationCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var _count = 0

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return _count
    }

    func increment() {
        lock.lock()
        _count += 1
        lock.unlock()
    }
}

@MainActor
private func waitUntil(
    timeoutNs: UInt64 = 2_000_000_000,
    condition: () -> Bool
) async throws {
    let start = DispatchTime.now().uptimeNanoseconds
    while !condition() {
        if DispatchTime.now().uptimeNanoseconds - start > timeoutNs {
            XCTFail("Timed out waiting for LibraryStore condition")
            return
        }
        try await Task.sleep(nanoseconds: 10_000_000)
    }
}
