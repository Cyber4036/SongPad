import Foundation
import SongPadAudio
import SongPadDataTesting
import SongPadModel
import XCTest

final class TranscodeSchedulerImplTests: XCTestCase {
    private var tempDir: URL!
    private var files: LocalTakeFileStore!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SongPadTranscodeSchedulerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        files = LocalTakeFileStore(rootURL: tempDir)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testTranscodeNowAwaitsAlreadyInFlightEnqueueTask() async throws {
        let takeId = "queued-take-1"
        _ = files.takeDir(takeId: takeId)
        let pcmRel = TakePaths.pcm(takeId)
        let pcmURL = files.fileURL(for: pcmRel)

        let writer = PcmWriter(fileURL: pcmURL)
        try writer.open(append: false)
        let totalFrames = AudioFormat.sampleRate // 1 second
        let samples: [Int16] = (0..<totalFrames).map { i in
            let theta = 2.0 * Double.pi * 440.0 * Double(i) / Double(AudioFormat.sampleRate)
            return Int16(sin(theta) * 10_000.0)
        }
        try writer.write(samples)
        try writer.close()

        let store = InMemoryStore()
        let baseTakes = FakeTakeRepository(store: store)
        let settings = FakeSettingsRepository()

        let draft = TakeDraft(
            takeId: takeId,
            songId: nil,
            newSongName: nil,
            name: "Idea 1",
            type: .voice,
            audio: CapturedAudio(
                takeId: takeId,
                relativePath: pcmRel,
                frames: Int64(totalFrames),
                byteSize: Int64(totalFrames * AudioFormat.bytesPerFrame),
                peaksPath: nil
            ),
            midi: nil
        )
        _ = await baseTakes.commit(draft: draft)

        let spyTakes = SlowGetTakeSpyRepository(wrapping: baseTakes, getTakeDelayNanos: 80_000_000)
        let scheduler = TranscodeSchedulerImpl(
            takes: spyTakes,
            files: files,
            settings: settings
        )

        // Start via enqueue, then immediately call transcodeNow for the same takeId.
        scheduler.enqueue(takeId: takeId)
        await scheduler.transcodeNow(takeId: takeId)

        // Must have awaited the single in-flight task until completion rather than returning early.
        XCTAssertEqual(spyTakes.getTakeCallCount, 1)
        let finalTake = await baseTakes.getTake(takeId: takeId)
        XCTAssertEqual(finalTake?.status, .ready)
        XCTAssertEqual(finalTake?.audio?.mimeType, AudioFormat.mimeM4a)
        XCTAssertFalse(FileManager.default.fileExists(atPath: pcmURL.path))
    }

    func testConcurrentTranscodeNowCallsShareSingleExecution() async throws {
        let takeId = "concurrent-take-1"
        _ = files.takeDir(takeId: takeId)
        let pcmRel = TakePaths.pcm(takeId)
        let pcmURL = files.fileURL(for: pcmRel)

        let writer = PcmWriter(fileURL: pcmURL)
        try writer.open(append: false)
        let samples = [Int16](repeating: 3_000, count: AudioFormat.sampleRate)
        try writer.write(samples)
        try writer.close()

        let store = InMemoryStore()
        let baseTakes = FakeTakeRepository(store: store)
        let settings = FakeSettingsRepository()
        let draft = TakeDraft(
            takeId: takeId,
            songId: nil,
            newSongName: nil,
            name: "Idea 2",
            type: .voice,
            audio: CapturedAudio(
                takeId: takeId,
                relativePath: pcmRel,
                frames: Int64(samples.count),
                byteSize: Int64(samples.count * AudioFormat.bytesPerFrame),
                peaksPath: nil
            ),
            midi: nil
        )
        _ = await baseTakes.commit(draft: draft)

        let spyTakes = SlowGetTakeSpyRepository(wrapping: baseTakes, getTakeDelayNanos: 80_000_000)
        let scheduler = TranscodeSchedulerImpl(
            takes: spyTakes,
            files: files,
            settings: settings
        )

        async let first: Void = scheduler.transcodeNow(takeId: takeId)
        async let second: Void = scheduler.transcodeNow(takeId: takeId)
        _ = await (first, second)

        XCTAssertEqual(spyTakes.getTakeCallCount, 1)
        let finalTake = await baseTakes.getTake(takeId: takeId)
        XCTAssertEqual(finalTake?.status, .ready)
    }
}

private final class SlowGetTakeSpyRepository: TakeRepository, @unchecked Sendable {
    private let wrapped: FakeTakeRepository
    private let getTakeDelayNanos: UInt64
    private let countBox = LockedBox<Int>(0)

    var getTakeCallCount: Int { countBox.value }

    init(wrapping wrapped: FakeTakeRepository, getTakeDelayNanos: UInt64) {
        self.wrapped = wrapped
        self.getTakeDelayNanos = getTakeDelayNanos
    }

    func observeForSong(songId: String) -> AsyncStream<[Take]> { wrapped.observeForSong(songId: songId) }
    func observeUnassigned() -> AsyncStream<[Take]> { wrapped.observeUnassigned() }
    func commit(draft: TakeDraft) async -> Result<Take, DomainException> { await wrapped.commit(draft: draft) }
    func assignToSong(takeId: String, songId: String) async -> Result<Void, DomainException> { await wrapped.assignToSong(takeId: takeId, songId: songId) }
    func rename(takeId: String, name: String) async -> Result<Void, DomainException> { await wrapped.rename(takeId: takeId, name: name) }
    func softDelete(takeId: String) async -> Result<Void, DomainException> { await wrapped.softDelete(takeId: takeId) }
    func findOrphaned() async -> [OrphanedTake] { await wrapped.findOrphaned() }
    func observeTake(takeId: String) -> AsyncStream<Take?> { wrapped.observeTake(takeId: takeId) }

    func getTake(takeId: String) async -> Take? {
        countBox.withLock { $0 += 1 }
        try? await Task.sleep(nanoseconds: getTakeDelayNanos)
        return await wrapped.getTake(takeId: takeId)
    }

    func markTranscoded(takeId: String, storedRelativePath: String, mimeType: String, byteSize: Int64) async -> Result<Void, DomainException> {
        await wrapped.markTranscoded(takeId: takeId, storedRelativePath: storedRelativePath, mimeType: mimeType, byteSize: byteSize)
    }

    func markFailed(takeId: String) async -> Result<Void, DomainException> { await wrapped.markFailed(takeId: takeId) }
    func markOrphaned(takeId: String) async -> Result<Void, DomainException> { await wrapped.markOrphaned(takeId: takeId) }
    func recoverOrphan(_ orphan: OrphanedTake, name: String) async -> Result<Take, DomainException> { await wrapped.recoverOrphan(orphan, name: name) }
    func hardDeleteOrphan(takeId: String) async -> Result<Void, DomainException> { await wrapped.hardDeleteOrphan(takeId: takeId) }
    func duplicate(takeId: String) async -> Result<Take, DomainException> { await wrapped.duplicate(takeId: takeId) }
    func nextDefaultName(type: TakeType) async -> String { await wrapped.nextDefaultName(type: type) }
    func nextDefaultNameForPrefix(_ prefix: String) async -> String { await wrapped.nextDefaultNameForPrefix(prefix) }
}
