import FeatureExport
import SongPadAudio
import SongPadDataTesting
import SongPadMIDI
import SongPadModel
import XCTest

final class SongPadImporterTests: XCTestCase {
    private var tempDir: URL!
    private var memory: InMemoryStore!
    private var songs: FakeSongRepository!
    private var takes: FakeTakeRepository!
    private var lyrics: FakeLyricsRepository!
    private var notes: FakeNoteRepository!
    private var files: LocalTakeFileStore!
    private var importer: SongPadImporterImpl!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FeatureImporterTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        memory = InMemoryStore()
        songs = FakeSongRepository(store: memory)
        takes = FakeTakeRepository(store: memory)
        lyrics = FakeLyricsRepository(store: memory)
        notes = FakeNoteRepository(store: memory)
        files = LocalTakeFileStore(rootURL: tempDir)
        importer = SongPadImporterImpl(
            songs: songs,
            takes: takes,
            lyrics: lyrics,
            notes: notes,
            files: files,
            pcmDecoder: PcmDecoder(fileStore: files),
            ids: SequentialIdGenerator(prefix: "imp")
        )
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func makeTestWavData(frameCount: Int = 24_000) throws -> Data {
        _ = files.takeDir(takeId: "src-wav")
        let pcmRel = TakePaths.pcm("src-wav")
        let pcmURL = files.fileURL(for: pcmRel)
        let writer = PcmWriter(fileURL: pcmURL)
        try writer.open(append: false)
        let samples: [Int16] = (0..<frameCount).map { i in
            let theta = 2.0 * Double.pi * 440.0 * Double(i) / Double(AudioFormat.sampleRate)
            return Int16(sin(theta) * 12_000.0)
        }
        try writer.write(samples)
        try writer.close()

        let wavURL = tempDir.appendingPathComponent("fixture.wav")
        let encoder = WavExportEncoder(decoder: PcmDecoder(fileStore: files))
        try encoder.encode(
            source: ExportSource(
                takeId: "src-wav",
                relativePath: pcmRel,
                mimeType: AudioFormat.mimeRawPcm,
                isLossless: true,
                durationMs: AudioFormat.framesToMs(Int64(frameCount)),
                byteSize: Int64(frameCount * 2)
            ),
            to: wavURL
        ) { _ in }
        return try Data(contentsOf: wavURL)
    }

    func testRoundTripSongBundleLegacyManifestAndLyricsAndNotesRestore() async throws {
        let legacyManifestJson = """
        {
          "schemaVersion": 1,
          "generator": "SongPad 0.1.0",
          "exportedAtMillis": 1700000000000,
          "mode": "EVERYTHING",
          "song": {
            "id": "orig-song",
            "name": "Recovered Midnight",
            "status": "ONGOING",
            "favorite": true,
            "createdAtMillis": 1700000000000,
            "updatedAtMillis": 1700000000000
          },
          "takes": [
            {
              "id": "orig-t1",
              "name": "Chorus vocal",
              "type": "VOICE",
              "durationMs": 8000,
              "createdAtMillis": 1700000000000,
              "sourceFormat": "m4a",
              "exportFormat": "m4a",
              "audioFile": "audio/01 Chorus vocal.m4a",
              "midiFile": null
            }
          ],
          "sections": [
            { "id": "s1", "tag": "VERSE", "label": "Verse 1", "sortOrder": 0 },
            { "id": "s2", "tag": "CHORUS", "label": "Chorus", "sortOrder": 1 }
          ],
          "notes": [
            { "id": "n1", "createdAtMillis": 1700000000000, "sectionRefId": null, "takeRefId": null }
          ]
        }
        """
        let legacyLyricsTxt = "[Verse 1]\nWalking down the empty street\n\n[Chorus]\nSing it back to me"
        let legacyNotesTxt = "[2023-11-14 22:13]\nCapo on 3rd fret"
        let fakeM4a = Data((0..<4096).map { UInt8($0 % 127) })

        let bundleURL = tempDir.appendingPathComponent("Export_Recovered_Midnight.songpad")
        try SongBundleWriter().write(
            entries: [
                .text(path: "song.json", content: legacyManifestJson),
                .text(path: "lyrics.txt", content: legacyLyricsTxt),
                .text(path: "notes.txt", content: legacyNotesTxt),
                .data(path: "audio/01 Chorus vocal.m4a", data: fakeM4a, stored: true),
            ],
            to: bundleURL
        )

        let staged = try await importer.stageImportURL(bundleURL, displayName: bundleURL.lastPathComponent, mimeType: nil).get()
        XCTAssertEqual(staged.kind, .songBundle)
        XCTAssertEqual(staged.bundleSongName, "Recovered Midnight")
        XCTAssertEqual(staged.bundleTakeCount, 1)
        XCTAssertEqual(staged.bundleSectionCount, 2)
        XCTAssertEqual(staged.bundleNoteCount, 1)
        XCTAssertEqual(staged.contentHash.count, 64)

        let committed = try await importer.commitStagedImport(staged, destination: .unfiled).get()
        guard case .songBundleImported(let songId, let songName, let takeCount, let sectionCount, let noteCount) = committed else {
            XCTFail("Expected songBundleImported, got \(committed)")
            return
        }
        XCTAssertEqual(songName, "Recovered Midnight")
        XCTAssertEqual(takeCount, 1)
        XCTAssertEqual(sectionCount, 2)
        XCTAssertEqual(noteCount, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.stagedPath))

        let detail = await songs.observeSong(songId: songId).firstValue()!!
        XCTAssertEqual(detail.takes.map(\.name), ["Chorus vocal"])
        XCTAssertEqual(detail.lyrics?.sections.map(\.bodyText), [
            "Walking down the empty street",
            "Sing it back to me",
        ])
        XCTAssertEqual(detail.notes.map(\.bodyText), ["Capo on 3rd fret"])

        // Re-staging identical bundle bytes detects SHA-256 / song duplicate warning.
        let bundleData = try Data(contentsOf: bundleURL)
        let dupStaged = try await importer.stageImportStream(
            displayName: "Renamed Copy.songpad",
            mimeType: AudioFormat.mimeSongpadProject
        ) {
            InputStream(data: bundleData)
        }.get()
        XCTAssertNotNil(dupStaged.duplicateWarning)
        importer.discardStagedImport(dupStaged)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dupStaged.stagedPath))
    }

    func testAudioImportAndSha256DuplicateDetectionWithRenamedFile() async throws {
        let wavData = try makeTestWavData(frameCount: 24_000)

        let staged1 = try await importer.stageImportData(
            wavData,
            displayName: "Guitar Hook.wav",
            mimeType: AudioFormat.mimeWav
        ).get()
        XCTAssertEqual(staged1.kind, .audio)
        XCTAssertNil(staged1.duplicateWarning)

        let targetSong = try await songs.create(name: "Existing Song").get()
        let result1 = try await importer.commitStagedImport(
            staged1,
            destination: .existingSong(songId: targetSong.id)
        ).get()
        guard case .takeImported(_, let takeName, let destSongId, _, let isMidi) = result1 else {
            XCTFail("Expected takeImported")
            return
        }
        XCTAssertEqual(takeName, "Guitar Hook")
        XCTAssertEqual(destSongId, targetSong.id)
        XCTAssertFalse(isMidi)

        // Stage the exact same WAV bytes under a completely different filename -> SHA-256 match!
        let staged2 = try await importer.stageImportData(
            wavData,
            displayName: "Completely Different Name.wav",
            mimeType: AudioFormat.mimeWav
        ).get()
        XCTAssertEqual(staged2.contentHash, staged1.contentHash)
        XCTAssertNotNil(staged2.duplicateWarning)
        importer.discardStagedImport(staged2)
    }

    func testStandaloneMidiGeneratesSilent8kHzWavAndSyntheticPeaksWave() async throws {
        let midiData = SmfWriter.write([
            MidiEvent(frameIndex: 0, note: 60, velocity: 100, isNoteOn: true),
            MidiEvent(frameIndex: 24_000, note: 60, velocity: 0, isNoteOn: false),
            MidiEvent(frameIndex: 24_000, note: 64, velocity: 90, isNoteOn: true),
            MidiEvent(frameIndex: 48_000, note: 64, velocity: 0, isNoteOn: false),
        ])

        let staged = try await importer.stageImportData(
            midiData,
            displayName: "Chord Idea.mid",
            mimeType: AudioFormat.mimeMidi
        ).get()
        XCTAssertEqual(staged.kind, .midi)
        XCTAssertEqual(staged.midiNoteCount, 2)
        XCTAssertGreaterThanOrEqual(staged.durationMs, 1_000)

        let committed = try await importer.commitStagedImport(
            staged,
            destination: .newSong(name: "MIDI Sketch")
        ).get()
        guard case .takeImported(let takeId, let takeName, let songId, _, let isMidi) = committed else {
            XCTFail("Expected takeImported")
            return
        }
        XCTAssertTrue(isMidi)
        XCTAssertEqual(takeName, "Chord Idea")
        XCTAssertNotNil(songId)

        let take = await takes.getTake(takeId: takeId)
        XCTAssertNotNil(take)
        XCTAssertNotNil(take?.midi)
        XCTAssertEqual(take?.audio?.mimeType, AudioFormat.mimeWav)

        // Verify silent 8 kHz 16-bit mono WAV header and zero PCM payload.
        let wavURL = files.fileURL(for: TakePaths.wav(takeId))
        let wavBytes = try Data(contentsOf: wavURL)
        XCTAssertGreaterThan(wavBytes.count, 44)
        XCTAssertEqual(String(bytes: wavBytes[0..<4], encoding: .ascii), "RIFF")
        XCTAssertEqual(String(bytes: wavBytes[8..<12], encoding: .ascii), "WAVE")
        let channels = UInt16(wavBytes[22]) | (UInt16(wavBytes[23]) << 8)
        let sampleRate = UInt32(wavBytes[24])
            | (UInt32(wavBytes[25]) << 8)
            | (UInt32(wavBytes[26]) << 16)
            | (UInt32(wavBytes[27]) << 24)
        let bitsPerSample = UInt16(wavBytes[34]) | (UInt16(wavBytes[35]) << 8)
        XCTAssertEqual(channels, 1)
        XCTAssertEqual(sampleRate, 8_000)
        XCTAssertEqual(bitsPerSample, 16)
        XCTAssertTrue(wavBytes.dropFirst(44).allSatisfy { $0 == 0 })

        // Verify synthetic peaks.wave generated from MIDI note density.
        let peaksURL = files.fileURL(for: TakePaths.peaks(takeId))
        let peaksData = try Data(contentsOf: peaksURL)
        XCTAssertEqual(String(bytes: peaksData[0..<4], encoding: .ascii), "SPKS")
        let peaks = PeakReducer.readPeaksFile(at: peaksURL)
        XCTAssertFalse(peaks.isEmpty)
        XCTAssertTrue(peaks.contains { $0 > 0 })
    }

    func testGracefulRejectionOfOggAndUnsupportedAudioCodecs() async {
        // Synthetic OggS container bytes with .ogg extension
        let oggBytes = Data([0x4F, 0x67, 0x67, 0x53, 0x00, 0x02, 0x00, 0x00, 0x11, 0x22])
        let resExt = await importer.stageImportData(oggBytes, displayName: "demo.ogg", mimeType: "audio/ogg")
        switch resExt {
        case .success:
            XCTFail("Expected .ogg import to fail gracefully")
        case .failure(let exception):
            guard let dataErr = exception.error as? DataError,
                  case .io(let detail) = dataErr else {
                XCTFail("Expected DataError.io, got \(exception.error)")
                return
            }
            XCTAssertTrue(detail.contains("Unsupported audio codec"), "Unexpected detail: \(detail)")
        }

        // Disguised OggS bytes with generic filename
        let resMagic = await importer.stageImportData(oggBytes, displayName: "mystery.bin", mimeType: "audio/vorbis")
        switch resMagic {
        case .success:
            XCTFail("Expected OggS magic import to fail gracefully")
        case .failure(let exception):
            guard let dataErr = exception.error as? DataError,
                  case .io(let detail) = dataErr else {
                XCTFail("Expected DataError.io, got \(exception.error)")
                return
            }
            XCTAssertTrue(detail.contains("Unsupported audio codec"))
        }
    }

    func testImportStoreStagingRemovalAndBatchCommitToNewSong() async throws {
        let wavData = try makeTestWavData(frameCount: 12_000)
        let lyricsData = Data("[Verse]\nFirst line\n\n[Chorus]\nBig hook".utf8)
        let importer = self.importer!
        let songsRepo = self.songs!

        let importStore = await MainActor.run {
            ImportStore(importer: importer, songs: songsRepo, autoObserveSongs: false)
        }
        await importStore.stageDataItems([
            (data: wavData, displayName: "Hook.wav", mimeType: AudioFormat.mimeWav),
            (data: lyricsData, displayName: "Hook_Lyrics.txt", mimeType: "text/plain"),
        ])

        await MainActor.run {
            XCTAssertFalse(importStore.state.isStaging)
            XCTAssertEqual(importStore.state.stagedItems.count, 2)
            XCTAssertTrue(importStore.state.hasNonBundleItems)

            importStore.setDestinationMode(.newSong)
            importStore.setNewSongName("Summer Hook")
        }
        await importStore.commitStagedImports()

        let completedSongId = await MainActor.run { () -> String? in
            XCTAssertFalse(importStore.state.isError)
            XCTAssertNotNil(importStore.state.completedSongId)
            XCTAssertTrue(importStore.state.stagedItems.isEmpty)
            return importStore.state.completedSongId
        }

        let detail = await songsRepo.observeSong(songId: completedSongId!).firstValue()!!
        XCTAssertEqual(detail.song.name, "Summer Hook")
        XCTAssertEqual(detail.takes.count, 1)
        XCTAssertEqual(detail.lyrics?.sections.count, 2)
    }
}
