import XCTest
@testable import SongPadMIDI
import SongPadModel
import SongPadDataTesting

final class EventsLogTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("songpad-midi-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testLogSurvivesTruncationAndRecoveryTruncatesToAudioFrameCount() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("events.log")
        let log = EventsLog(fileURL: fileURL)
        log.open()
        log.append(MidiEvent(frameIndex: 1_000, note: 60, velocity: 100, isNoteOn: true))
        log.append(MidiEvent(frameIndex: 5_000, note: 60, velocity: 0, isNoteOn: false))
        log.append(MidiEvent(frameIndex: 9_000, note: 64, velocity: 90, isNoteOn: true))
        log.append(MidiEvent(frameIndex: 20_000, note: 64, velocity: 0, isNoteOn: false))
        log.close()

        // Simulate crash mid-record: chop 5 bytes off the end.
        let bytes = try Data(contentsOf: fileURL)
        try bytes.prefix(bytes.count - 5).write(to: fileURL)

        let all = EventsLog.read(fileURL: fileURL)
        XCTAssertEqual(all.count, 3 + 1)
        XCTAssertFalse(all.last!.isNoteOn)
        XCTAssertEqual(all.last?.note, 64)

        let truncated = EventsLog.read(fileURL: fileURL, maxFrameExclusive: 6_000)
        XCTAssertEqual(truncated.map(\.frameIndex), [1_000, 5_000])
    }

    func testEngineCommitsOneTakeWithMidiSidecarFromFrameIndexedEvents() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let files = LocalTakeFileStore(rootURL: dir)
        let recorder = FakeAudioRecorderEngine()
        let engine = MidiCaptureEngineImpl(recorder: recorder, files: files, ids: SequentialIdGenerator(prefix: "m"))
        engine.beginTake("take1")
        engine.onKeyDown(note: 60, velocity: 100, eventTimeNanos: 1_000_000_000)
        engine.onKeyUp(note: 60, eventTimeNanos: 1_500_000_000)
        engine.flushLog()
        XCTAssertTrue(files.exists(TakePaths.eventsLog("take1")))

        let asset = try await engine.commit(takeId: "take1").get()!
        XCTAssertEqual(asset.relativePath, "takes/take1/performance.mid")
        XCTAssertEqual(asset.eventCount, 2)
        XCTAssertFalse(files.exists(TakePaths.eventsLog("take1")))

        let bytes = try Data(contentsOf: files.fileURL(for: asset.relativePath))
        XCTAssertEqual(String(data: bytes.prefix(4), encoding: .ascii), "MThd")
        let (firstDelta, _) = Vlq.decode(bytes, offset: 0x16 + 7)
        XCTAssertEqual(firstDelta, 48_000 / 50)
    }

    func testVoiceOnlyTakeCommitsNilAndLeavesNoFiles() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let files = LocalTakeFileStore(rootURL: dir)
        let engine = MidiCaptureEngineImpl(recorder: FakeAudioRecorderEngine(), files: files, ids: SequentialIdGenerator())
        engine.beginTake("t")
        let asset = try await engine.commit(takeId: "t").get()
        XCTAssertNil(asset)
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: files.fileURL(for: "takes/t").path)) ?? []
        XCTAssertTrue(contents.isEmpty)
    }

    func testRecoveryConvertsSurvivingLogTruncatedToRecoveredPcm() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let files = LocalTakeFileStore(rootURL: dir)
        let log = EventsLog(fileURL: files.fileURL(for: TakePaths.eventsLog("r")))
        log.open()
        log.append(MidiEvent(frameIndex: 100, note: 60, velocity: 80, isNoteOn: true))
        log.append(MidiEvent(frameIndex: 96_000, note: 60, velocity: 0, isNoteOn: false))
        log.close()

        let engine = MidiCaptureEngineImpl(recorder: FakeAudioRecorderEngine(), files: files, ids: SequentialIdGenerator())
        let asset = engine.recover(takeId: "r", frameCount: 48_000)!
        XCTAssertEqual(asset.eventCount, 2)
        XCTAssertFalse(files.exists(TakePaths.eventsLog("r")))
        XCTAssertTrue(files.exists(TakePaths.midi("r")))
    }

    func testLogReads24RecordsAndBeginTakeIsIdempotent() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let f = dir.appendingPathComponent("many_events.log")
        let log = EventsLog(fileURL: f)
        log.open()
        for i in 0..<24 {
            let isOn = i % 2 == 0
            log.append(MidiEvent(
                frameIndex: Int64(i) * 1_000,
                note: 60 + (i / 2) % 12,
                velocity: isOn ? 100 : 0,
                isNoteOn: isOn
            ))
            if i % 4 == 0 { log.sync() }
        }
        log.close()

        let events = EventsLog.read(fileURL: f)
        XCTAssertEqual(events.count, 24)
        XCTAssertEqual(events.first?.frameIndex, 0)
        XCTAssertEqual(events.last?.frameIndex, 23_000)

        let files = LocalTakeFileStore(rootURL: dir)
        let engine = MidiCaptureEngineImpl(recorder: FakeAudioRecorderEngine(), files: files, ids: SequentialIdGenerator(prefix: "id"))
        engine.beginTake("dup_take")
        engine.onKeyDown(note: 60, velocity: 100, eventTimeNanos: 1_000_000_000)
        engine.beginTake("dup_take") // Idempotent
        engine.onKeyUp(note: 60, eventTimeNanos: 1_500_000_000)
        let committed = try await engine.commit(takeId: "dup_take").get()
        XCTAssertNotNil(committed)
        XCTAssertEqual(committed?.eventCount, 2)
    }
}
