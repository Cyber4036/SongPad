#if canImport(AVFAudio)
import AVFAudio
#endif
import FeatureNudges
import Foundation
import Observation
import SongPadModel
import SongPadUI

@MainActor
@Observable
public final class SettingsStore {
    @ObservationIgnored private let settings: any SettingsRepository
    @ObservationIgnored private let files: any TakeFileStore
    @ObservationIgnored private let notificationClient: any NotificationCenterClient
    @ObservationIgnored private let taskBox = SettingsTaskBox()

    public private(set) var qualityMode: QualityMode
    public private(set) var themeVariant: String?
    public private(set) var nudgesEnabled: Bool
    public private(set) var storageUsedBytes: Int64 = 0
    public private(set) var takeDirCount: Int = 0
    public private(set) var micGranted: Bool = false
    public private(set) var notificationsGranted: Bool = false

    public var isNudgesEnabled: Bool {
        get { nudgesEnabled }
        set {
            nudgesEnabled = newValue
            Task { await setNudgesEnabled(newValue) }
        }
    }

    public var isLosslessRecording: Bool {
        get { qualityMode == .lossless }
        set {
            let target: QualityMode = newValue ? .lossless : .standard
            qualityMode = target
            Task { await setQualityMode(target) }
        }
    }

    public var themePreference: ThemePreference {
        ThemePreference.fromStorageValue(themeVariant)
    }

    public init(
        settings: any SettingsRepository,
        files: any TakeFileStore,
        notificationClient: any NotificationCenterClient = UNUserNotificationCenterClient(),
        autoStart: Bool = true
    ) {
        self.settings = settings
        self.files = files
        self.notificationClient = notificationClient
        self.qualityMode = settings.currentQualityMode
        self.themeVariant = settings.currentThemeVariant
        self.nudgesEnabled = settings.areNudgesEnabled

        if autoStart {
            start()
        }
    }

    deinit {
        taskBox.cancel()
    }

    public func start() {
        guard !taskBox.isActive else { return }
        let settingsRepo = self.settings
        let task = Task { [weak self] in
            await withTaskGroup(of: Void.self) { group in
                group.addTask { [weak self] in
                    for await mode in settingsRepo.qualityModeStream {
                        if Task.isCancelled { break }
                        await MainActor.run { [weak self] in
                            guard let self, self.qualityMode != mode else { return }
                            self.qualityMode = mode
                        }
                    }
                }
                group.addTask { [weak self] in
                    for await variant in settingsRepo.themeVariantStream {
                        if Task.isCancelled { break }
                        await MainActor.run { [weak self] in
                            guard let self, self.themeVariant != variant else { return }
                            self.themeVariant = variant
                        }
                    }
                }
                group.addTask { [weak self] in
                    for await enabled in settingsRepo.nudgesEnabledStream {
                        if Task.isCancelled { break }
                        await MainActor.run { [weak self] in
                            guard let self, self.nudgesEnabled != enabled else { return }
                            self.nudgesEnabled = enabled
                        }
                    }
                }
            }
        }
        taskBox.set(task)
    }

    public func stop() {
        taskBox.cancel()
    }

    public func setQualityMode(_ mode: QualityMode) async {
        qualityMode = mode
        await settings.setQualityMode(mode)
    }

    public func setThemeVariant(_ name: String?) async {
        themeVariant = name
        await settings.setThemeVariant(name)
    }

    public func setThemePreference(_ preference: ThemePreference) async {
        await setThemeVariant(preference.toStorageValue())
    }

    public func setNudgesEnabled(_ enabled: Bool) async {
        nudgesEnabled = enabled
        await settings.setNudgesEnabled(enabled)
        if enabled && !notificationsGranted {
            notificationsGranted = await notificationClient.requestAuthorizationIfNeeded()
        }
    }

    public func refreshStorage() async {
        let store = self.files
        let stats = await Task.detached(priority: .utility) { () -> (bytes: Int64, count: Int) in
            let dirs = store.listTakeDirs()
            let fm = FileManager.default
            var totalBytes: Int64 = 0
            for dir in dirs {
                if let enumerator = fm.enumerator(
                    at: dir,
                    includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for case let fileURL as URL in enumerator {
                        if let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                           values.isRegularFile == true,
                           let size = values.fileSize {
                            totalBytes += Int64(size)
                        }
                    }
                }
            }
            return (totalBytes, dirs.count)
        }.value

        storageUsedBytes = stats.bytes
        takeDirCount = stats.count
    }

    public func refreshPermissions() async {
        #if canImport(AVFAudio)
        micGranted = AVAudioApplication.shared.recordPermission == .granted
        #else
        micGranted = false
        #endif
        notificationsGranted = await notificationClient.authorizationStatusGranted()
    }
}

private final class SettingsTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<Void, Never>?

    var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return task != nil
    }

    func set(_ newTask: Task<Void, Never>) {
        lock.lock()
        let previous = task
        task = newTask
        lock.unlock()
        previous?.cancel()
    }

    func cancel() {
        lock.lock()
        let previous = task
        task = nil
        lock.unlock()
        previous?.cancel()
    }
}
