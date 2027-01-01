import FeatureExport
import FeatureNudges
import FeatureSong
import Foundation
import SongPadAudio
import SongPadData
import SongPadDataTesting
import SongPadModel
import SongPadUI
@testable import SongPadApp
import XCTest

private final class StubNotificationClient: NotificationCenterClient, @unchecked Sendable {
    private let lock = NSLock()
    private var granted: Bool
    private let requestResult: Bool
    private(set) var requestAuthorizationCallCount = 0

    init(granted: Bool = true, requestResult: Bool = true) {
        self.granted = granted
        self.requestResult = requestResult
    }

    func authorizationStatusGranted() async -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return granted
    }

    func requestAuthorizationIfNeeded() async -> Bool {
        lock.lock()
        requestAuthorizationCallCount += 1
        granted = requestResult
        let result = granted
        lock.unlock()
        return result
    }

    func addRequest(_ payload: ScheduledNotificationPayload) async {}
    func removeRequests(identifiers: [String]) {}
    func removeRequestsMatching(songId: String?, takeId: String?) async {}
}

final class SettingsAndRoutingTests: XCTestCase {
    func testAppRouteCodableRoundTrip() throws {
        let routes: [AppRoute] = [
            .record(songId: "song-1", initialType: .voicePiano, autoStart: true, openLyrics: true),
            .record(songId: nil, initialType: .voice, autoStart: false, openLyrics: false),
            .songDetail(songId: "song-2", tab: .takes, targetId: "take-9"),
            .search(songId: "song-3"),
            .search(songId: nil),
            .export(songId: "song-4", takeId: "take-2"),
            .settings,
        ]

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(routes)
        let decoded = try decoder.decode([AppRoute].self, from: data)

        XCTAssertEqual(decoded, routes)
    }

    @MainActor
    func testSettingsStorePersistsQualityThemeAndNudges() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SongPadAppTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let suiteName = "com.songpad.app.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let repo = SettingsRepositoryImpl(userDefaults: defaults)
        let fileStore = FileTakeFileStore(rootURL: tempDir)
        let store = SettingsStore(
            settings: repo,
            files: fileStore,
            notificationClient: StubNotificationClient(),
            autoStart: false
        )

        XCTAssertEqual(store.qualityMode, .standard)
        XCTAssertNil(store.themeVariant)
        XCTAssertTrue(store.nudgesEnabled)

        await store.setQualityMode(.lossless)
        await store.setThemePreference(ThemePreference(personality: .melodyStudio, mode: .dark))
        await store.setNudgesEnabled(false)

        XCTAssertEqual(store.qualityMode, .lossless)
        XCTAssertEqual(store.themeVariant, "MELODY_DARK")
        XCTAssertFalse(store.nudgesEnabled)

        // Verify persistence across a fresh SettingsRepositoryImpl + SettingsStore instance.
        let reloadedRepo = SettingsRepositoryImpl(userDefaults: defaults)
        let reloadedStore = SettingsStore(
            settings: reloadedRepo,
            files: fileStore,
            notificationClient: StubNotificationClient(),
            autoStart: false
        )

        XCTAssertEqual(reloadedStore.qualityMode, .lossless)
        XCTAssertEqual(reloadedStore.themeVariant, "MELODY_DARK")
        XCTAssertEqual(reloadedStore.themePreference, ThemePreference(personality: .melodyStudio, mode: .dark))
        XCTAssertFalse(reloadedStore.nudgesEnabled)
    }

    @MainActor
    func testAppGroupImportCoordinatorDrainsStagedImportsAndCleansUpBatchDir() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SongPadAppTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: tempDir)
        }

        let memory = InMemoryStore()
        let songs = FakeSongRepository(store: memory)
        let takes = FakeTakeRepository(store: memory)
        let lyrics = FakeLyricsRepository(store: memory)
        let notes = FakeNoteRepository(store: memory)
        let files = LocalTakeFileStore(rootURL: tempDir.appendingPathComponent("app_files", isDirectory: true))
        let importer = SongPadImporterImpl(
            songs: songs,
            takes: takes,
            lyrics: lyrics,
            notes: notes,
            files: files,
            pcmDecoder: PcmDecoder(fileStore: files)
        )
        let importStore = ImportStore(importer: importer, songs: songs, autoObserveSongs: false)

        let stagingRoot = tempDir.appendingPathComponent("staged_imports", isDirectory: true)
        let batchDir = stagingRoot.appendingPathComponent("batch-001", isDirectory: true)
        try FileManager.default.createDirectory(at: batchDir, withIntermediateDirectories: true)

        let lyricsContent = "[Verse 1]\nNeon echoes in the rain\n"
        try Data(lyricsContent.utf8).write(to: batchDir.appendingPathComponent("0-Shared_Lyrics.txt"))

        let manifest = StagedAppGroupManifest(
            batchId: "batch-001",
            createdAtMillis: 1_700_000_000_000,
            items: [
                .init(fileName: "0-Shared_Lyrics.txt", displayName: "Shared_Lyrics.txt", mimeType: "text/plain"),
            ]
        )
        let manifestData = try JSONEncoder().encode(manifest)
        try manifestData.write(to: batchDir.appendingPathComponent(AppGroupImportConstants.manifestFileName))

        let coordinator = AppGroupImportCoordinator(stagingRootURL: stagingRoot)
        let drained = await coordinator.drainStagedImports(into: importStore)

        XCTAssertTrue(drained)
        XCTAssertFalse(FileManager.default.fileExists(atPath: batchDir.path))
        XCTAssertEqual(importStore.state.stagedItems.count, 1)
        XCTAssertEqual(importStore.state.stagedItems.first?.kind, .lyrics)
        XCTAssertEqual(importStore.state.stagedItems.first?.displayName, "Shared_Lyrics.txt")
        XCTAssertTrue(importStore.state.isOpen)

        // Second drain should be a no-op.
        let secondDrain = await coordinator.drainStagedImports(into: importStore)
        XCTAssertFalse(secondDrain)
    }

    @MainActor
    func testSetNudgesEnabledRequestsAuthorizationOnlyWhenNotGranted() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SongPadAppTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let suiteName = "com.songpad.app.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let repo = SettingsRepositoryImpl(userDefaults: defaults)
        let fileStore = FileTakeFileStore(rootURL: tempDir)
        let client = StubNotificationClient(granted: false, requestResult: true)
        let store = SettingsStore(
            settings: repo,
            files: fileStore,
            notificationClient: client,
            autoStart: false
        )

        XCTAssertFalse(store.notificationsGranted)
        await store.setNudgesEnabled(false)
        XCTAssertEqual(client.requestAuthorizationCallCount, 0)
        XCTAssertFalse(store.notificationsGranted)

        await store.setNudgesEnabled(true)
        XCTAssertEqual(client.requestAuthorizationCallCount, 1)
        XCTAssertTrue(store.notificationsGranted)
        XCTAssertTrue(store.nudgesEnabled)

        // Subsequent toggle on does not re-request when already granted.
        await store.setNudgesEnabled(false)
        await store.setNudgesEnabled(true)
        XCTAssertEqual(client.requestAuthorizationCallCount, 1)
    }

    @MainActor
    func testSettingsStoreKeyPathTogglesAndLifecycle() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SongPadAppTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let suiteName = "com.songpad.app.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let repo = SettingsRepositoryImpl(userDefaults: defaults)
        let fileStore = FileTakeFileStore(rootURL: tempDir)
        var store: SettingsStore? = SettingsStore(
            settings: repo,
            files: fileStore,
            notificationClient: StubNotificationClient(granted: true, requestResult: true),
            autoStart: true
        )

        store?.isLosslessRecording = true
        store?.isNudgesEnabled = false
        try await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(repo.currentQualityMode, .lossless)
        XCTAssertFalse(repo.areNudgesEnabled)

        store?.stop()
        store = nil
    }
}
