import CoreGraphics
import XCTest
@testable import FeatureCapture
import SongPadDataTesting
import SongPadModel

final class RecoveryAndLayoutTests: XCTestCase {
    @MainActor
    func testColdStartRecoveryDiscardsSubSecondNoiseAndRecoversValidOrphans() async throws {
        let memStore = InMemoryStore()
        let takes = FakeTakeRepository(store: memStore)
        let transcodes = FakeTranscodeScheduler()
        let recoverUseCase = RecoverTakeUseCase(takes: takes, transcodes: transcodes, clock: memStore.clock)
        let coordinator = AudioRecoveryCoordinator(takes: takes, recoverTake: recoverUseCase)

        let noiseOrphan = OrphanedTake(
            takeId: "orphan-noise",
            relativePcmTmpPath: TakePaths.pcmTmp("orphan-noise"),
            byteSize: AudioFormat.bytesForFrames(48_000 / 2), // 500 ms < 1,000 ms
            hasDbRow: true,
            hasEventsLog: false,
            songId: nil
        )
        let validOrphan1 = OrphanedTake(
            takeId: "orphan-valid-1",
            relativePcmTmpPath: TakePaths.pcmTmp("orphan-valid-1"),
            byteSize: AudioFormat.bytesForFrames(48_000 * 3), // 3,000 ms >= 1,000 ms
            hasDbRow: false,
            hasEventsLog: false,
            songId: nil
        )
        let validOrphan2 = OrphanedTake(
            takeId: "orphan-valid-2",
            relativePcmTmpPath: TakePaths.pcmTmp("orphan-valid-2"),
            byteSize: AudioFormat.bytesForFrames(48_000 * 2), // 2,000 ms >= 1,000 ms
            hasDbRow: false,
            hasEventsLog: false,
            songId: nil
        )
        takes.orphans = [noiseOrphan, validOrphan1, validOrphan2]

        await coordinator.scanForRecoverableOrphans()

        // Sub-second orphan was hard-deleted automatically as noise.
        XCTAssertEqual(takes.hardDeleted, ["orphan-noise"])
        guard case .prompt(let orphans) = coordinator.phase else {
            return XCTFail("Expected .prompt phase, got \(coordinator.phase)")
        }
        XCTAssertEqual(orphans.map(\.takeId), ["orphan-valid-1", "orphan-valid-2"])

        // Keep first orphan -> moves to unfiled take and enqueues transcode.
        await coordinator.keep(validOrphan1)
        XCTAssertEqual(transcodes.enqueued, ["orphan-valid-1"])
        let recoveredTake = await takes.getTake(takeId: "orphan-valid-1")
        XCTAssertNotNil(recoveredTake)
        XCTAssertTrue(recoveredTake?.name.hasPrefix("Recovered take (") == true)

        // Confirm discard on remaining orphan.
        coordinator.requestDiscardAll()
        guard case .confirmDiscard(let remaining) = coordinator.phase else {
            return XCTFail("Expected .confirmDiscard")
        }
        XCTAssertEqual(remaining.map(\.takeId), ["orphan-valid-2"])

        await coordinator.confirmDiscardAll()
        XCTAssertEqual(coordinator.phase, .idle)
        XCTAssertEqual(takes.hardDeleted, ["orphan-noise", "orphan-valid-2"])
    }

    @MainActor
    func testColdStartRecoveryTransitionsToRestoredWhenAllOrphansKept() async {
        let memStore = InMemoryStore()
        let takes = FakeTakeRepository(store: memStore)
        let transcodes = FakeTranscodeScheduler()
        let recoverUseCase = RecoverTakeUseCase(takes: takes, transcodes: transcodes, clock: memStore.clock)
        let coordinator = AudioRecoveryCoordinator(takes: takes, recoverTake: recoverUseCase)

        let valid = OrphanedTake(
            takeId: "orphan-keep-only",
            relativePcmTmpPath: TakePaths.pcmTmp("orphan-keep-only"),
            byteSize: AudioFormat.bytesForFrames(48_000), // exactly 1,000 ms
            hasDbRow: false,
            hasEventsLog: false,
            songId: nil
        )
        takes.orphans = [valid]

        await coordinator.scanForRecoverableOrphans()
        await coordinator.keepAll()

        guard case .restored(let restoredTakes) = coordinator.phase else {
            return XCTFail("Expected .restored, got \(coordinator.phase)")
        }
        XCTAssertEqual(restoredTakes.map(\.id), ["orphan-keep-only"])
        XCTAssertEqual(transcodes.enqueued, ["orphan-keep-only"])
    }

    func testPianoKeyLayoutGeometryAndHitTesting() {
        let whites = PianoKeyLayout.whiteNotes(startNote: 48, octaves: 2)
        let blacks = PianoKeyLayout.blackNotes(startNote: 48, octaves: 2)
        XCTAssertEqual(whites.count, 14) // 2 octaves * 7 white keys
        XCTAssertEqual(blacks.count, 10) // 2 octaves * 5 black keys
        XCTAssertEqual(PianoKeyLayout.noteLabel(for: 48), "C3")
        XCTAssertEqual(PianoKeyLayout.noteLabel(for: 60), "C4")
        XCTAssertEqual(PianoKeyLayout.noteLabel(for: 61), "C#4")

        let size = CGSize(width: 140, height: 100) // 10pt per white key
        // Bottom half near first white key -> C3 (48)
        XCTAssertEqual(PianoKeyLayout.noteAt(point: CGPoint(x: 5, y: 80), size: size, whiteNotes: whites, blackNotes: blacks), 48)
        // Top half on boundary between C3 and D3 -> C#3 (49)
        XCTAssertEqual(PianoKeyLayout.noteAt(point: CGPoint(x: 10, y: 30), size: size, whiteNotes: whites, blackNotes: blacks), 49)
        // Bottom half at same x -> D3 (50) or C3 (48), never black key
        let bottomHit = PianoKeyLayout.noteAt(point: CGPoint(x: 12, y: 85), size: size, whiteNotes: whites, blackNotes: blacks)
        XCTAssertEqual(bottomHit, 50)
    }

    @MainActor
    func testMidiTakeBinderAndPermissionServiceWrapper() {
        let binder = NoopMidiTakeBinder()
        binder.beginTake("take-1")

        var opened = false
        let perm = MicrophonePermissionService(settingsOpener: {
            opened = true
        })
        perm.openAppSettings()
        XCTAssertTrue(opened)
    }
}
