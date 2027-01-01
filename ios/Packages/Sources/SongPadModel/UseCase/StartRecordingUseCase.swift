import Foundation

public protocol StorageProbe: Sendable {
    func freeBytes() -> Int64
}

public final class StartRecordingUseCase: Sendable {
    private let engine: any AudioRecorderEngine
    private let settings: any SettingsRepository
    private let ids: any IdGenerator
    private let clock: any Clock
    private let storage: any StorageProbe

    public init(
        engine: any AudioRecorderEngine,
        settings: any SettingsRepository,
        ids: any IdGenerator,
        clock: any Clock,
        storage: any StorageProbe
    ) {
        self.engine = engine
        self.settings = settings
        self.ids = ids
        self.clock = clock
        self.storage = storage
    }

    public func invoke(type: TakeType, songId: String?) async -> Result<CaptureSession, DomainException> {
        let storageState = StorageState.of(
            freeBytes: storage.freeBytes(),
            lowThreshold: AudioFormat.lowStorageBytes,
            criticalThreshold: AudioFormat.criticalStorageBytes
        )
        guard case .normal = storageState else {
            return domainFailure(CaptureError.lowStorage(freeBytes: storageState.freeBytes))
        }

        let mode = await settings.qualityModeStream.firstValue() ?? settings.currentQualityMode
        let session = CaptureSession(
            takeId: ids.newId(),
            type: type,
            songId: songId,
            qualityMode: mode,
            startedAtMillis: clock.nowMillis()
        )
        let config = CaptureConfig(
            takeId: session.takeId,
            takeType: type,
            qualityMode: mode,
            songId: songId
        )
        return await engine.start(config: config).map { session }
    }
}
