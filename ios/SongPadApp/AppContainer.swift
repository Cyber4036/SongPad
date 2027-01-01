import FeatureCapture
import FeatureExport
import FeatureNudges
import FeatureSearch
import FeatureSong
import Foundation
import os
import SongPadAudio
import SongPadData
import SongPadMIDI
import SongPadModel
import SongPadUI

/// OSLog-backed `Logger` implementation for the iOS app.
public final class AppOSLogger: SongPadModel.Logger, Sendable {
    private let subsystem = "com.songpad.app"

    public init() {}

    public func d(_ tag: String, _ message: String) {
        let log = os.Logger(subsystem: subsystem, category: tag)
        log.debug("\(message, privacy: .public)")
    }

    public func i(_ tag: String, _ message: String) {
        let log = os.Logger(subsystem: subsystem, category: tag)
        log.info("\(message, privacy: .public)")
    }

    public func w(_ tag: String, _ message: String, error: (any Error)?) {
        let log = os.Logger(subsystem: subsystem, category: tag)
        if let error {
            log.warning("\(message, privacy: .public): \(error.localizedDescription, privacy: .public)")
        } else {
            log.warning("\(message, privacy: .public)")
        }
    }

    public func e(_ tag: String, _ message: String, error: (any Error)?) {
        let log = os.Logger(subsystem: subsystem, category: tag)
        if let error {
            log.error("\(message, privacy: .public): \(error.localizedDescription, privacy: .public)")
        } else {
            log.error("\(message, privacy: .public)")
        }
    }
}

/// Bridges `SongPadAudio.AudioRecoveryManager` to `FeatureSong.LibraryRecoveryCoordinating`.
public final class AudioRecoveryLibraryAdapter: LibraryRecoveryCoordinating, @unchecked Sendable {
    private let manager: AudioRecoveryManager

    public init(manager: AudioRecoveryManager) {
        self.manager = manager
    }

    public var stateStream: AsyncStream<LibraryRecoveryState> {
        let upstream = manager.stateStream
        return AsyncStream { continuation in
            let task = Task {
                for await state in upstream {
                    if Task.isCancelled { break }
                    continuation.yield(Self.map(state))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    public var currentState: LibraryRecoveryState {
        Self.map(manager.currentState)
    }

    public func setState(_ state: LibraryRecoveryState) {
        manager.setState(Self.unmap(state))
    }

    public func clear() {
        manager.clear()
    }

    private static func map(_ state: AudioRecoveryManager.RecoveryState) -> LibraryRecoveryState {
        switch state {
        case .none:
            return .none
        case .prompt(let orphans):
            return .prompt(orphans: orphans)
        case .restoring:
            return .restoring
        case .restored(let takeIds):
            return .restored(takeIds: takeIds)
        case .discardConfirm(let orphans):
            return .discardConfirm(orphans: orphans)
        }
    }

    private static func unmap(_ state: LibraryRecoveryState) -> AudioRecoveryManager.RecoveryState {
        switch state {
        case .none:
            return .none
        case .prompt(let orphans):
            return .prompt(orphans: orphans)
        case .restoring:
            return .restoring
        case .restored(let takeIds):
            return .restored(takeIds: takeIds)
        case .discardConfirm(let orphans):
            return .discardConfirm(orphans: orphans)
        }
    }
}

/// Root dependency injection container wiring all data, audio, MIDI, domain, and feature components.
@MainActor
public final class AppContainer {
    public let logger: AppOSLogger
    public let clock: SystemClock
    public let ids: UuidV7
    public let fileStore: FileTakeFileStore
    public let draftStore: FileLyricsDraftStore
    public let database: SongPadDatabase

    // Repositories & Search
    public let settingsRepository: SettingsRepositoryImpl
    public let songRepository: SongRepositoryImpl
    public let takeRepository: TakeRepositoryImpl
    public let lyricsRepository: LyricsRepositoryImpl
    public let noteRepository: NoteRepositoryImpl
    public let nudgeRepository: NudgeRepositoryImpl
    public let searchEngine: SearchEngineImpl
    public let exportSourceResolver: ExportSourceResolverImpl

    // Audio, MIDI & Storage
    public let storageProbe: AppleStorageProbe
    public let audioSessionGuard: AudioSessionGuard
    public let recorderEngine: AudioRecorderEngineImpl
    public let midiCaptureEngine: MidiCaptureEngineImpl
    public let midiTakeBinder: MidiCaptureEngineBinder
    public let pianoSampler: PianoSamplerEngineImpl
    public let playbackController: PlaybackControllerImpl
    public let transcoder: ExtAudioFileTranscoder
    public let transcodeScheduler: TranscodeSchedulerImpl
    public let pcmDecoder: PcmDecoder
    public let recoveryManager: AudioRecoveryManager
    public let recoveryCoordinator: AudioRecoveryLibraryAdapter

    // Reminders, Export, Import & Maintenance
    public let notificationClient: UNUserNotificationCenterClient
    public let reminderScheduler: LocalNotificationReminderScheduler
    public let exportJobRunner: LocalExportJobRunner
    public let importer: SongPadImporterImpl
    public let purgeTask: PurgeTask
    public let orphanCleanupTask: OrphanCleanupTask
    public let maintenanceScheduler: BackgroundMaintenanceScheduler
    public let importCoordinator: AppGroupImportCoordinator
    public let deepLinkResolver: DeepLinkResolver

    // Shared App-Wide Stores
    public let settingsStore: SettingsStore
    public let nudgesStore: NudgesStore
    public let importStore: ImportStore
    public let libraryStore: LibraryStore

    public init(
        rootURL: URL = FileTakeFileStore.defaultRootURL(),
        userDefaults: UserDefaults = .standard,
        appGroupStagingRootURL: URL? = nil
    ) {
        let logger = AppOSLogger()
        let clock = SystemClock.shared
        let ids = UuidV7.shared
        let fileStore = FileTakeFileStore(rootURL: rootURL)
        let draftStore = FileLyricsDraftStore(rootDir: fileStore.rootURL)

        let dbURL = fileStore.rootURL.appendingPathComponent("songpad.sqlite", isDirectory: false)
        let database: SongPadDatabase
        do {
            database = try SongPadDatabase.open(at: dbURL)
        } catch {
            logger.e("AppContainer", "Failed to open SQLite database at \(dbURL.path), using fallback", error: error)
            database = try! SongPadDatabase.inMemory()
        }

        let settingsRepository = SettingsRepositoryImpl(userDefaults: userDefaults)
        let songRepository = SongRepositoryImpl(db: database, ids: ids, clock: clock, draftStore: draftStore)
        let takeRepository = TakeRepositoryImpl(db: database, files: fileStore, ids: ids, clock: clock)
        let lyricsRepository = LyricsRepositoryImpl(db: database, ids: ids, clock: clock, draftStore: draftStore)
        let noteRepository = NoteRepositoryImpl(db: database, ids: ids, clock: clock)
        let nudgeRepository = NudgeRepositoryImpl(db: database, ids: ids, clock: clock)
        let searchEngine = SearchEngineImpl(db: database)
        let exportSourceResolver = ExportSourceResolverImpl(db: database)

        let storageProbe = AppleStorageProbe(rootURL: fileStore.rootURL)
        let audioSessionGuard = AudioSessionGuard()
        let recorderEngine = AudioRecorderEngineImpl(
            files: fileStore,
            sessionGuard: audioSessionGuard,
            storageProbe: storageProbe
        )
        let midiCaptureEngine = MidiCaptureEngineImpl(
            recorder: recorderEngine,
            files: fileStore,
            ids: ids
        )
        recorderEngine.onSyncCadence = { [weak midiCaptureEngine] in
            midiCaptureEngine?.flushLog()
        }
        let midiTakeBinder = MidiCaptureEngineBinder(engine: midiCaptureEngine)
        let pianoSampler = PianoSamplerEngineImpl(sessionGuard: audioSessionGuard)
        let playbackController = PlaybackControllerImpl(files: fileStore, sessionGuard: audioSessionGuard)

        let transcoder = ExtAudioFileTranscoder()
        let transcodeScheduler = TranscodeSchedulerImpl(
            takes: takeRepository,
            files: fileStore,
            settings: settingsRepository,
            transcoder: transcoder
        )
        let pcmDecoder = PcmDecoder(fileStore: fileStore)
        let recoveryManager = AudioRecoveryManager(takes: takeRepository)
        let recoveryCoordinator = AudioRecoveryLibraryAdapter(manager: recoveryManager)

        let notificationClient = UNUserNotificationCenterClient()
        let reminderScheduler = LocalNotificationReminderScheduler(
            clock: clock,
            client: notificationClient,
            requestAuthorizationOnSchedule: true
        )
        let exportJobRunner = LocalExportJobRunner(
            songs: songRepository,
            resolver: exportSourceResolver,
            files: fileStore,
            clock: clock
        )
        let importer = SongPadImporterImpl(
            songs: songRepository,
            takes: takeRepository,
            lyrics: lyricsRepository,
            notes: noteRepository,
            files: fileStore,
            pcmDecoder: pcmDecoder,
            ids: ids
        )

        let purgeTask = PurgeTask(db: database, files: fileStore, clock: clock)
        let orphanCleanupTask = OrphanCleanupTask(db: database, files: fileStore, clock: clock, logger: logger)
        let maintenanceScheduler = BackgroundMaintenanceScheduler(
            purgeTask: purgeTask,
            orphanCleanupTask: orphanCleanupTask,
            defaults: userDefaults,
            clock: clock,
            logger: logger
        )
        let importCoordinator = AppGroupImportCoordinator(
            stagingRootURL: appGroupStagingRootURL,
            logger: logger
        )
        let deepLinkResolver = DeepLinkResolver(songs: songRepository, takes: takeRepository)

        let settingsStore = SettingsStore(
            settings: settingsRepository,
            files: fileStore,
            notificationClient: notificationClient
        )
        let nudgesStore = NudgesStore(
            nudges: nudgeRepository,
            settings: settingsRepository,
            clock: clock,
            reminderScheduler: reminderScheduler
        )
        let importStore = ImportStore(
            importer: importer,
            songs: songRepository
        )

        let peaksLoader: PeaksLoader = { [fileStore] relativePath in
            await Task.detached(priority: .userInitiated) {
                PeakReducer.readPeaksFile(at: fileStore.fileURL(for: relativePath))
            }.value
        }
        let pianoTimelineLoader: PianoTimelineLoader = { [takeRepository, fileStore] takeId in
            let take = await takeRepository.getTake(takeId: takeId)
            return await Task.detached(priority: .userInitiated) {
                let midiURL = take?.midi.map { fileStore.fileURL(for: $0.relativePath) }
                let eventsRel = TakePaths.eventsLog(takeId)
                let eventsURL = fileStore.exists(eventsRel) ? fileStore.fileURL(for: eventsRel) : nil
                return PianoNoteAnalyzer.loadFromFiles(midiURL: midiURL, eventsLogURL: eventsURL)
            }.value
        }

        let libraryStore = LibraryStore(
            songs: songRepository,
            takes: takeRepository,
            settings: settingsRepository,
            recoveryCoordinator: recoveryCoordinator,
            recoverTake: RecoverTakeUseCase(takes: takeRepository, transcodes: transcodeScheduler, clock: clock),
            playback: playbackController,
            peaksLoader: peaksLoader,
            logger: logger,
            searchEngine: searchEngine,
            lyrics: lyricsRepository,
            nudges: nudgeRepository,
            importer: importer,
            pianoTimelineLoader: pianoTimelineLoader,
            pianoSampler: pianoSampler
        )

        self.logger = logger
        self.clock = clock
        self.ids = ids
        self.fileStore = fileStore
        self.draftStore = draftStore
        self.database = database
        self.settingsRepository = settingsRepository
        self.songRepository = songRepository
        self.takeRepository = takeRepository
        self.lyricsRepository = lyricsRepository
        self.noteRepository = noteRepository
        self.nudgeRepository = nudgeRepository
        self.searchEngine = searchEngine
        self.exportSourceResolver = exportSourceResolver
        self.storageProbe = storageProbe
        self.audioSessionGuard = audioSessionGuard
        self.recorderEngine = recorderEngine
        self.midiCaptureEngine = midiCaptureEngine
        self.midiTakeBinder = midiTakeBinder
        self.pianoSampler = pianoSampler
        self.playbackController = playbackController
        self.transcoder = transcoder
        self.transcodeScheduler = transcodeScheduler
        self.pcmDecoder = pcmDecoder
        self.recoveryManager = recoveryManager
        self.recoveryCoordinator = recoveryCoordinator
        self.notificationClient = notificationClient
        self.reminderScheduler = reminderScheduler
        self.exportJobRunner = exportJobRunner
        self.importer = importer
        self.purgeTask = purgeTask
        self.orphanCleanupTask = orphanCleanupTask
        self.maintenanceScheduler = maintenanceScheduler
        self.importCoordinator = importCoordinator
        self.deepLinkResolver = deepLinkResolver
        self.settingsStore = settingsStore
        self.nudgesStore = nudgesStore
        self.importStore = importStore
        self.libraryStore = libraryStore
    }

    public func makeCaptureStore() -> CaptureStore {
        CaptureStore(
            engine: recorderEngine,
            playback: playbackController,
            midi: midiCaptureEngine,
            midiBinder: midiTakeBinder,
            piano: pianoSampler,
            settings: settingsRepository,
            startRecording: StartRecordingUseCase(
                engine: recorderEngine,
                settings: settingsRepository,
                ids: ids,
                clock: clock,
                storage: storageProbe
            ),
            finalizeTake: FinalizeTakeUseCase(
                engine: recorderEngine,
                midi: midiCaptureEngine,
                takes: takeRepository,
                settings: settingsRepository,
                transcodes: transcodeScheduler
            ),
            discardRecording: DiscardRecordingUseCase(
                engine: recorderEngine,
                midi: midiCaptureEngine
            ),
            songs: songRepository,
            lyrics: lyricsRepository,
            storageProbe: storageProbe,
            logger: logger
        )
    }

    public func makeSongDetailStore() -> SongDetailStore {
        let peaksLoader: PeaksLoader = { [fileStore] relativePath in
            await Task.detached(priority: .userInitiated) {
                PeakReducer.readPeaksFile(at: fileStore.fileURL(for: relativePath))
            }.value
        }
        let pianoTimelineLoader: PianoTimelineLoader = { [takeRepository, fileStore] takeId in
            let take = await takeRepository.getTake(takeId: takeId)
            return await Task.detached(priority: .userInitiated) {
                let midiURL = take?.midi.map { fileStore.fileURL(for: $0.relativePath) }
                let eventsRel = TakePaths.eventsLog(takeId)
                let eventsURL = fileStore.exists(eventsRel) ? fileStore.fileURL(for: eventsRel) : nil
                return PianoNoteAnalyzer.loadFromFiles(midiURL: midiURL, eventsLogURL: eventsURL)
            }.value
        }

        return SongDetailStore(
            songs: songRepository,
            takes: takeRepository,
            lyricsRepo: lyricsRepository,
            notesRepo: noteRepository,
            playback: playbackController,
            startRecording: StartRecordingUseCase(
                engine: recorderEngine,
                settings: settingsRepository,
                ids: ids,
                clock: clock,
                storage: storageProbe
            ),
            finalizeTake: FinalizeTakeUseCase(
                engine: recorderEngine,
                midi: midiCaptureEngine,
                takes: takeRepository,
                settings: settingsRepository,
                transcodes: transcodeScheduler
            ),
            discardRecording: DiscardRecordingUseCase(
                engine: recorderEngine,
                midi: midiCaptureEngine
            ),
            peaksLoader: peaksLoader,
            logger: logger,
            importer: importer,
            pianoTimelineLoader: pianoTimelineLoader,
            pianoSampler: pianoSampler,
            nudges: nudgeRepository,
            reminderScheduler: reminderScheduler,
            clock: clock,
            fileStore: fileStore,
            ids: ids
        )
    }

    public func makeSearchStore() -> SearchStore {
        SearchStore(engine: searchEngine)
    }

    public func makeExportStore() -> ExportStore {
        ExportStore(
            songs: songRepository,
            resolver: exportSourceResolver,
            settings: settingsRepository,
            runner: exportJobRunner,
            clock: clock
        )
    }
}
