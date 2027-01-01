import FeatureExport
import SongPadAudio
import SongPadDataTesting
import SongPadModel
import XCTest

private final class ScriptedExportRunner: ExportJobRunner, @unchecked Sendable {
    private let statuses: [ExportJobStatus]
    private let lock = NSLock()
    private var _cancelledCount = 0

    var cancelledCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _cancelledCount
    }

    init(statuses: [ExportJobStatus]) {
        self.statuses = statuses
    }

    func start(request: ExportRequest) -> AsyncStream<ExportJobStatus> {
        let snapshot = statuses
        return AsyncStream { continuation in
            for status in snapshot {
                continuation.yield(status)
            }
            continuation.finish()
        }
    }

    func cancel(request: ExportRequest) {
        lock.lock()
        _cancelledCount += 1
        lock.unlock()
    }
}

final class ExportPlannerAndWriterTests: XCTestCase {
    private var tempDir: URL!
    private var store: InMemoryStore!
    private var songs: FakeSongRepository!
    private var takes: FakeTakeRepository!
    private var lyrics: FakeLyricsRepository!
    private var notes: FakeNoteRepository!
    private var resolver: FakeExportSourceResolver!
    private var settings: FakeSettingsRepository!
    private var files: LocalTakeFileStore!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FeatureExportTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        store = InMemoryStore()
        songs = FakeSongRepository(store: store)
        takes = FakeTakeRepository(store: store)
        lyrics = FakeLyricsRepository(store: store)
        notes = FakeNoteRepository(store: store)
        resolver = FakeExportSourceResolver(store: store)
        settings = FakeSettingsRepository()
        files = LocalTakeFileStore(rootURL: tempDir)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func seedSongWithAssets() async throws -> String {
        let song = try await songs.create(name: "Neon Rain").get()

        _ = files.takeDir(takeId: "t1")
        let m4aURL = files.fileURL(for: TakePaths.m4a("t1"))
        try Data((0..<2048).map { UInt8($0 % 251) }).write(to: m4aURL)
        _ = try await takes.commit(
            draft: TakeDraft(
                takeId: "t1",
                name: "Verse idea",
                type: .voice,
                songId: song.id,
                newSongName: nil,
                audio: CapturedAudio(
                    takeId: "t1",
                    relativePath: TakePaths.pcm("t1"),
                    frames: 48_000 * 10,
                    byteSize: AudioFormat.bytesForFrames(48_000 * 10),
                    peaksPath: nil
                ),
                midi: nil,
                qualityMode: .standard
            )
        ).get()
        _ = try await takes.markTranscoded(
            takeId: "t1",
            storedRelativePath: TakePaths.m4a("t1"),
            mimeType: AudioFormat.mimeM4a,
            byteSize: 2048
        ).get()

        memoryAdvanceClock(1_000)
        _ = files.takeDir(takeId: "t2")
        let flacURL = files.fileURL(for: TakePaths.flac("t2"))
        try Data((0..<4096).map { UInt8(($0 * 3) % 251) }).write(to: flacURL)
        let midiURL = files.fileURL(for: TakePaths.midi("t2"))
        try Data([0x4D, 0x54, 0x68, 0x64, 0x00, 0x00, 0x00, 0x06, 0x00, 0x00, 0x00, 0x01, 0x01, 0xE0]).write(to: midiURL)

        _ = try await takes.commit(
            draft: TakeDraft(
                takeId: "t2",
                name: "Piano sketch",
                type: .piano,
                songId: song.id,
                newSongName: nil,
                audio: CapturedAudio(
                    takeId: "t2",
                    relativePath: TakePaths.pcm("t2"),
                    frames: 48_000 * 5,
                    byteSize: AudioFormat.bytesForFrames(48_000 * 5),
                    peaksPath: nil
                ),
                midi: MidiAsset(id: "m2", takeId: "t2", relativePath: TakePaths.midi("t2"), ppq: 480, byteSize: 14, eventCount: 1),
                qualityMode: .lossless
            )
        ).get()
        _ = try await takes.markTranscoded(
            takeId: "t2",
            storedRelativePath: TakePaths.flac("t2"),
            mimeType: AudioFormat.mimeFlac,
            byteSize: 4096
        ).get()

        let section = try await lyrics.insertSection(songId: song.id, tag: .chorus, customLabel: nil, atIndex: nil).get()
        _ = try await lyrics.updateSectionText(sectionId: section.id, bodyText: "neon rain on the window").get()
        _ = try await notes.create(draft: NoteDraft(songId: song.id, bodyText: "Try @Chorus louder")).get()
        return song.id
    }

    private func memoryAdvanceClock(_ ms: Int64) {
        store.clock.advance(by: ms)
    }

    func testHonestyLabelsMatchSpecification() {
        XCTAssertEqual(
            ExportAudioFormat.wav.label(sourceIsLossless: false),
            "Uncompressed — for DAWs (decoded from compressed source)"
        )
        XCTAssertEqual(
            ExportAudioFormat.wav.label(sourceIsLossless: true),
            "Uncompressed — for DAWs (bit-exact from lossless)"
        )
        XCTAssertEqual(ExportAudioFormat.stored.label(sourceIsLossless: true), "Lossless (FLAC)")
        XCTAssertEqual(ExportAudioFormat.stored.label(sourceIsLossless: false), "Compressed — small files (M4A)")
        XCTAssertEqual(ExportAudioFormat.mp3.label(sourceIsLossless: false), "MP3 — universal compatibility")
    }

    func testPlannerBuildsSummaryManifestAndDirectOutputs() async throws {
        let songId = try await seedSongWithAssets()
        let detail = await songs.observeSong(songId: songId).firstValue()!!
        let planner = ExportPlanner(resolver: resolver, clock: store.clock)

        let allPlan = await planner.plan(
            detail: detail,
            request: ExportRequest(songId: songId, mode: .everything, audioFormat: .wav)
        )
        XCTAssertEqual(allPlan.summary.takeCount, 2)
        XCTAssertEqual(allPlan.summary.losslessTakeCount, 1)
        XCTAssertTrue(allPlan.summary.hasLossyTakes)
        XCTAssertEqual(allPlan.summary.midiCount, 1)
        XCTAssertEqual(allPlan.summary.sectionCount, 1)
        XCTAssertEqual(allPlan.summary.noteCount, 1)
        XCTAssertEqual(allPlan.summary.outputMimeType, AudioFormat.mimeSongpadProject)
        XCTAssertTrue(allPlan.summary.outputFileName.hasSuffix(".songpad"))
        XCTAssertEqual(allPlan.takes.map(\.audioEntryPath), ["audio/01 Verse idea.wav", "audio/02 Piano sketch.wav"])
        XCTAssertEqual(allPlan.takes[1].midiEntryPath, "midi/02 Piano sketch.mid")

        let zipPlan = await planner.plan(
            detail: detail,
            request: ExportRequest(songId: songId, mode: .everything, audioFormat: .stored, bundleFormat: .zip)
        )
        XCTAssertEqual(zipPlan.summary.outputMimeType, "application/zip")
        XCTAssertTrue(zipPlan.summary.outputFileName.hasSuffix(".zip"))

        let singleWav = await planner.plan(
            detail: detail,
            request: ExportRequest(songId: songId, mode: .audioTakes, audioFormat: .wav, takeId: "t1")
        )
        XCTAssertEqual(singleWav.takes.count, 1)
        XCTAssertEqual(singleWav.summary.selectedTakeName, "Verse idea")
        XCTAssertFalse(singleWav.summary.selectedTakeHasMidi)
        XCTAssertEqual(singleWav.summary.outputMimeType, AudioFormat.mimeWav)
        XCTAssertTrue(singleWav.summary.outputFileName.hasSuffix(".wav"))

        let singleMidi = await planner.plan(
            detail: detail,
            request: ExportRequest(songId: songId, mode: .midiOnly, audioFormat: .stored, takeId: "t2")
        )
        XCTAssertEqual(singleMidi.takes.count, 1)
        XCTAssertTrue(singleMidi.summary.selectedTakeHasMidi)
        XCTAssertEqual(singleMidi.summary.outputMimeType, AudioFormat.mimeMidi)
        XCTAssertTrue(singleMidi.summary.outputFileName.hasSuffix(".mid"))

        let lyricsOnly = await planner.plan(
            detail: detail,
            request: ExportRequest(songId: songId, mode: .lyricsOnly, audioFormat: .stored)
        )
        XCTAssertTrue(lyricsOnly.takes.isEmpty)
        XCTAssertEqual(lyricsOnly.summary.outputMimeType, "text/plain")
        XCTAssertTrue(lyricsOnly.summary.outputFileName.hasSuffix(".txt"))

        let manifest = planner.manifest(plan: allPlan, exportedAtMillis: 1_700_000_000_000, generator: "SongPad/1.0")
        XCTAssertEqual(manifest.schemaVersion, 1)
        XCTAssertEqual(manifest.takes.map(\.sourceFormat), ["m4a", "flac"])
        XCTAssertEqual(manifest.sections.first?.bodyText, "neon rain on the window")
        XCTAssertEqual(manifest.notes.first?.bodyText, "Try @Chorus louder")

        let encoded = try SongBundleManifest.makeEncoder().encode(manifest)
        let jsonString = String(data: encoded, encoding: .utf8) ?? ""
        XCTAssertTrue(jsonString.contains("\"schemaVersion\" : 1"))
        // Android kotlinx.serialization (explicitNulls = true) requires explicit null keys for nullable fields.
        XCTAssertTrue(jsonString.contains("\"midiFile\" : null"), "Expected explicit null for midiFile: \(jsonString)")
        XCTAssertTrue(jsonString.contains("\"sectionRefId\" : null"), "Expected explicit null for sectionRefId: \(jsonString)")
        XCTAssertTrue(jsonString.contains("\"takeRefId\" : null"), "Expected explicit null for takeRefId: \(jsonString)")
        XCTAssertTrue(jsonString.contains("\"customLabel\" : null"), "Expected explicit null for customLabel: \(jsonString)")
        let decoded = try SongBundleManifest.makeDecoder().decode(SongBundleManifest.self, from: encoded)
        XCTAssertEqual(decoded, manifest)
    }

    func testSongBundleWriterCreatesSongpadAndZipWithStoredMediaAndDeflatedText() throws {
        let mediaURL = tempDir.appendingPathComponent("a.m4a")
        let mediaBytes = Data((0..<40_000).map { UInt8($0 % 251) })
        try mediaBytes.write(to: mediaURL)

        let songpadURL = tempDir.appendingPathComponent(
            SongBundleWriter.bundleFileName(songName: "Neon/Rain: v2", atMillis: 1_700_000_000_000, extension: "songpad")
        )
        XCTAssertTrue(songpadURL.lastPathComponent.hasPrefix("Export_Neon_Rain_ v2_"))
        XCTAssertTrue(songpadURL.lastPathComponent.hasSuffix(".songpad"))

        let writer = SongBundleWriter()
        var seenPaths: [String] = []
        let entries: [SongBundleWriter.Entry] = [
            .text(path: "song.json", content: "{\"schemaVersion\":1}"),
            .text(path: "lyrics.txt", content: "[Chorus]\nneon rain"),
            .file(path: "audio/01 a.m4a", fileURL: mediaURL, stored: true),
        ]
        try writer.write(entries: entries, to: songpadURL) { _, _, path, _ in
            if !path.isEmpty { seenPaths.append(path) }
            return true
        }
        XCTAssertTrue(seenPaths.contains("song.json"))
        XCTAssertTrue(seenPaths.contains("lyrics.txt"))
        XCTAssertTrue(seenPaths.contains("audio/01 a.m4a"))

        let readEntries = try writer.readEntries(at: songpadURL)
        let byPath = Dictionary(uniqueKeysWithValues: readEntries.map { ($0.path, $0) })
        XCTAssertEqual(Set(byPath.keys), ["song.json", "lyrics.txt", "audio/01 a.m4a"])
        XCTAssertEqual(byPath["song.json"]?.isCompressed, true)
        XCTAssertEqual(byPath["lyrics.txt"]?.isCompressed, true)
        XCTAssertEqual(byPath["audio/01 a.m4a"]?.isCompressed, false) // STORED
        XCTAssertEqual(byPath["audio/01 a.m4a"]?.data, mediaBytes)

        // Abort leaves no partial archive behind.
        let abortedURL = tempDir.appendingPathComponent("aborted.zip")
        XCTAssertThrowsError(
            try writer.write(entries: entries, to: abortedURL) { index, _, _, _ in
                index < 1
            }
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: abortedURL.path))
    }

    func testLocalExportJobRunnerProducesValidSongpadBundleAndDirectLyrics() async throws {
        let songId = try await seedSongWithAssets()
        let runner = LocalExportJobRunner(
            songs: songs,
            resolver: resolver,
            files: files,
            clock: store.clock
        )

        var doneURL: URL?
        var doneMime: String?
        for await status in runner.start(request: ExportRequest(songId: songId, mode: .everything, audioFormat: .stored, bundleFormat: .songpad)) {
            if case .done(let url, _, _, let mimeType) = status {
                doneURL = url
                doneMime = mimeType
            } else if case .failed(let error) = status {
                XCTFail("Unexpected export failure: \(error.message)")
            }
        }
        XCTAssertNotNil(doneURL)
        XCTAssertEqual(doneMime, AudioFormat.mimeSongpadProject)
        let entries = try SongBundleWriter().readEntries(at: doneURL!)
        let paths = Set(entries.map(\.path))
        XCTAssertTrue(paths.contains("song.json"))
        XCTAssertTrue(paths.contains("lyrics.txt"))
        XCTAssertTrue(paths.contains("notes.txt"))
        XCTAssertTrue(paths.contains("audio/01 Verse idea.m4a"))
        XCTAssertTrue(paths.contains("audio/02 Piano sketch.flac"))
        XCTAssertTrue(paths.contains("midi/02 Piano sketch.mid"))

        // Direct lyrics export
        var lyricsURL: URL?
        var lyricsMime: String?
        for await status in runner.start(request: ExportRequest(songId: songId, mode: .lyricsOnly, audioFormat: .stored)) {
            if case .done(let url, _, _, let mimeType) = status {
                lyricsURL = url
                lyricsMime = mimeType
            }
        }
        XCTAssertEqual(lyricsMime, "text/plain")
        let txt = try String(contentsOf: lyricsURL!, encoding: .utf8)
        XCTAssertTrue(txt.contains("neon rain on the window"))
        XCTAssertTrue(txt.contains("Try @Chorus louder"))
    }

    func testExportStoreTransitionsAndNothingToExportGuard() async throws {
        let songId = try await seedSongWithAssets()
        let songsRepo = self.songs!
        let resolver = self.resolver!
        let settingsRepo = self.settings!
        let clock = self.store.clock
        let bundleFileURL = self.tempDir.appendingPathComponent("x.songpad")

        let runner = ScriptedExportRunner(statuses: [
            .queued,
            .running(progress: 0.5, item: "01 Verse idea.m4a"),
            .done(fileURL: bundleFileURL, fileName: "x.songpad", byteSize: 12345, mimeType: AudioFormat.mimeSongpadProject),
        ])
        let exportStore = await MainActor.run {
            let s = ExportStore(
                songs: songsRepo,
                resolver: resolver,
                settings: settingsRepo,
                runner: runner,
                clock: clock
            )
            s.bind(songId: songId)
            return s
        }
        defer { Task { @MainActor in exportStore.stop() } }

        try? await Task.sleep(nanoseconds: 50_000_000)
        await MainActor.run {
            if case .selecting(_, let summary) = exportStore.state {
                XCTAssertEqual(summary?.takeCount, 2)
            } else {
                XCTFail("Expected .selecting state")
            }
            exportStore.start()
        }

        try? await Task.sleep(nanoseconds: 50_000_000)
        await MainActor.run {
            XCTAssertEqual(
                exportStore.state,
                .success(bundleName: "x.songpad", byteSize: 12345, mimeType: AudioFormat.mimeSongpadProject)
            )
            exportStore.reset()
        }

        try? await Task.sleep(nanoseconds: 50_000_000)
        await MainActor.run {
            if case .selecting = exportStore.state {
                // Expected
            } else {
                XCTFail("Expected reset back to .selecting")
            }
        }

        // Empty song triggers ExportError.nothingToExport without running the job runner.
        let emptySong = try await songsRepo.create(name: "Empty").get()
        let emptyStore = await MainActor.run {
            let s = ExportStore(
                songs: songsRepo,
                resolver: resolver,
                settings: settingsRepo,
                runner: ScriptedExportRunner(statuses: []),
                clock: clock
            )
            s.bind(songId: emptySong.id)
            return s
        }
        defer { Task { @MainActor in emptyStore.stop() } }
        try? await Task.sleep(nanoseconds: 50_000_000)
        await MainActor.run {
            emptyStore.start()
            XCTAssertEqual(emptyStore.state, .failure(error: .nothingToExport))
        }

        // Cancel transitions cleanly.
        let cancelRunner = ScriptedExportRunner(statuses: [.queued, .running(progress: 0.2, item: nil)])
        let cancelStore = await MainActor.run {
            let s = ExportStore(
                songs: songsRepo,
                resolver: resolver,
                settings: settingsRepo,
                runner: cancelRunner,
                clock: clock
            )
            s.bind(songId: songId)
            return s
        }
        defer { Task { @MainActor in cancelStore.stop() } }
        try? await Task.sleep(nanoseconds: 50_000_000)
        await MainActor.run {
            cancelStore.start()
            cancelStore.cancel()
            XCTAssertEqual(cancelStore.state, .cancelled)
        }
        XCTAssertEqual(cancelRunner.cancelledCount, 1)
    }
}
