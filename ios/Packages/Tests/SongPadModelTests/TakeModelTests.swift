import XCTest
@testable import SongPadModel

final class TakeModelTests: XCTestCase {
    func testAudioFormatConstantsMatchSpec() {
        XCTAssertEqual(AudioFormat.bytesPerMs, 96)
        XCTAssertEqual(AudioFormat.durationMsForBytes(96 * 1000 * 161), 161_000)
        XCTAssertEqual(AudioFormat.framesToMs(48_000 * 15), 15_000)
    }

    func testPathsDeriveFromTakeIdAndNeverStoreAbsolutePaths() {
        XCTAssertEqual(TakePaths.pcmTmp("abc"), "takes/abc/audio.pcm.tmp")
        XCTAssertEqual(TakePaths.stored("abc", mode: .lossless), "takes/abc/audio.flac")
        XCTAssertEqual(TakePaths.takeIdOf("takes/abc/audio.m4a"), "abc")
        XCTAssertNil(TakePaths.takeIdOf("notes/n/image.jpg"))
    }

    func testOrphanNoiseThresholdIsOneSecond() {
        let short = OrphanedTake(takeId: "t", relativePcmTmpPath: "p", byteSize: 96 * 900, hasDbRow: false, hasEventsLog: false, songId: nil)
        let ok = OrphanedTake(takeId: "t", relativePcmTmpPath: "p", byteSize: 96 * 1500, hasDbRow: false, hasEventsLog: false, songId: nil)
        XCTAssertTrue(short.isNoise)
        XCTAssertFalse(ok.isNoise)
    }

    func testSongStatusTransitionsAreReversibleWithReverseLabels() {
        XCTAssertEqual(SongStatusTransitions.toggleFinished(.ongoing), .finished)
        XCTAssertEqual(SongStatusTransitions.toggleFinished(.finished), .ongoing)
        XCTAssertEqual(SongStatusTransitions.archiveActionLabel(.archived), "Unarchive")
        XCTAssertFalse(SongStatusTransitions.matches(status: .archived, favorite: false, filter: .all))
        XCTAssertTrue(SongStatusTransitions.matches(status: .archived, favorite: true, filter: .favorites))
    }

    func testStorageStateThresholds() {
        XCTAssertEqual(
            StorageState.of(freeBytes: 1 << 30, lowThreshold: AudioFormat.lowStorageBytes, criticalThreshold: AudioFormat.criticalStorageBytes),
            .normal(freeBytes: 1 << 30)
        )
        XCTAssertEqual(
            StorageState.of(freeBytes: 50 << 20, lowThreshold: AudioFormat.lowStorageBytes, criticalThreshold: AudioFormat.criticalStorageBytes),
            .low(freeBytes: 50 << 20)
        )
        XCTAssertEqual(
            StorageState.of(freeBytes: 5 << 20, lowThreshold: AudioFormat.lowStorageBytes, criticalThreshold: AudioFormat.criticalStorageBytes),
            .critical(freeBytes: 5 << 20)
        )
    }

    func testDurationFormat() {
        XCTAssertEqual(DurationFormat.mmss(161_000), "2:41")
        XCTAssertEqual(DurationFormat.mmss(3_723_000), "1:02:03")
        XCTAssertEqual(DurationFormat.mmss(0), "0:00")
    }
}
