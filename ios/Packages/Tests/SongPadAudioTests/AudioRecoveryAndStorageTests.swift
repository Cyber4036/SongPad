import Foundation
import SongPadAudio
import SongPadDataTesting
import SongPadModel
import XCTest

final class AudioRecoveryAndStorageTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SongPadRecoveryTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testRecoveryDiscardsSubOneSecondNoiseAndPromptsForRecoverableTake() async {
        let store = InMemoryStore()
        let takes = FakeTakeRepository(store: store)

        let noise = OrphanedTake(
            takeId: "noise-1",
            relativePcmTmpPath: TakePaths.pcmTmp("noise-1"),
            byteSize: AudioFormat.bytesPerMs * 500, // 500 ms < 1,000 ms floor
            hasDbRow: false,
            hasEventsLog: false,
            songId: nil
        )
        let recoverable = OrphanedTake(
            takeId: "keep-1",
            relativePcmTmpPath: TakePaths.pcmTmp("keep-1"),
            byteSize: AudioFormat.bytesPerMs * 2_500, // 2,500 ms >= 1,000 ms
            hasDbRow: true,
            hasEventsLog: false,
            songId: "song-1"
        )
        let row = Take(
            id: "keep-1",
            songId: "song-1",
            name: "Recording",
            type: .voice,
            status: .recording,
            durationMs: 0,
            audio: nil,
            midi: nil,
            meta: .create(now: 1000)
        )
        store.takes.update { current in
            var copy = current
            copy[row.id] = row
            return copy
        }
        takes.orphans = [noise, recoverable]

        let manager = AudioRecoveryManager(takes: takes)
        await manager.scanOnce()

        XCTAssertEqual(takes.hardDeleted, ["noise-1"])
        XCTAssertEqual(store.takes.value["keep-1"]?.status, .orphaned)
        XCTAssertEqual(manager.currentState, .prompt(orphans: [recoverable]))

        // Second scanOnce() is a no-op
        takes.orphans = []
        await manager.scanOnce()
        XCTAssertEqual(manager.currentState, .prompt(orphans: [recoverable]))
    }

    func testAppleStorageProbeReportsPositiveBytesEvenForUncreatedSubdir() {
        let probe = AppleStorageProbe(rootURL: tempDir.appendingPathComponent("nested/uncreated", isDirectory: true))
        XCTAssertGreaterThan(probe.freeBytes(), 0)
    }
}
