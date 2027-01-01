import Foundation
import SongPadModel

public final class SettingsRepositoryImpl: SettingsRepository, @unchecked Sendable {
    private enum Keys {
        static let qualityMode = "quality_mode"
        static let firstSaveDisclosureDismissed = "first_save_disclosure_dismissed"
        static let exportDisclosureSeen = "export_disclosure_seen"
        static let nudgesEnabled = "nudges_enabled"
        static let lastNudgeAt = "last_nudge_at"
        static let themeVariant = "theme_variant"
        static let firstTakeSaved = "first_take_saved"
    }

    private let lock = NSLock()
    private let defaults: UserDefaults

    private let qualityChannel: CurrentValueChannel<QualityMode>
    private let firstSaveChannel: CurrentValueChannel<Bool>
    private let exportSeenChannel: CurrentValueChannel<Bool>
    private let nudgesEnabledChannel: CurrentValueChannel<Bool>
    private let lastNudgeAtChannel: CurrentValueChannel<Int64?>
    private let themeVariantChannel: CurrentValueChannel<String?>
    private let firstTakeSavedChannel: CurrentValueChannel<Bool>

    public init(userDefaults: UserDefaults = .standard) {
        self.defaults = userDefaults

        let initialQuality = userDefaults.string(forKey: Keys.qualityMode)
            .flatMap(QualityMode.init(rawValue:)) ?? .standard
        let initialFirstSave = userDefaults.bool(forKey: Keys.firstSaveDisclosureDismissed)
        let initialExportSeen = userDefaults.bool(forKey: Keys.exportDisclosureSeen)
        let initialNudges = userDefaults.object(forKey: Keys.nudgesEnabled) as? Bool ?? true
        let initialLastNudge = (userDefaults.object(forKey: Keys.lastNudgeAt) as? NSNumber)?.int64Value
        let initialTheme = userDefaults.string(forKey: Keys.themeVariant)
        let initialFirstTake = userDefaults.bool(forKey: Keys.firstTakeSaved)

        self.qualityChannel = CurrentValueChannel(initialQuality)
        self.firstSaveChannel = CurrentValueChannel(initialFirstSave)
        self.exportSeenChannel = CurrentValueChannel(initialExportSeen)
        self.nudgesEnabledChannel = CurrentValueChannel(initialNudges)
        self.lastNudgeAtChannel = CurrentValueChannel(initialLastNudge)
        self.themeVariantChannel = CurrentValueChannel(initialTheme)
        self.firstTakeSavedChannel = CurrentValueChannel(initialFirstTake)
    }

    public var qualityModeStream: AsyncStream<QualityMode> { qualityChannel.stream() }
    public var currentQualityMode: QualityMode { qualityChannel.value }
    public func setQualityMode(_ mode: QualityMode) async {
        lock.lock()
        defaults.set(mode.rawValue, forKey: Keys.qualityMode)
        qualityChannel.value = mode
        lock.unlock()
    }

    public var firstSaveDisclosureDismissedStream: AsyncStream<Bool> { firstSaveChannel.stream() }
    public var isFirstSaveDisclosureDismissed: Bool { firstSaveChannel.value }
    public func dismissFirstSaveDisclosure() async {
        lock.lock()
        defaults.set(true, forKey: Keys.firstSaveDisclosureDismissed)
        firstSaveChannel.value = true
        lock.unlock()
    }

    public var exportDisclosureSeenStream: AsyncStream<Bool> { exportSeenChannel.stream() }
    public var isExportDisclosureSeen: Bool { exportSeenChannel.value }
    public func markExportDisclosureSeen() async {
        lock.lock()
        defaults.set(true, forKey: Keys.exportDisclosureSeen)
        exportSeenChannel.value = true
        lock.unlock()
    }

    public var nudgesEnabledStream: AsyncStream<Bool> { nudgesEnabledChannel.stream() }
    public var areNudgesEnabled: Bool { nudgesEnabledChannel.value }
    public func setNudgesEnabled(_ enabled: Bool) async {
        lock.lock()
        defaults.set(enabled, forKey: Keys.nudgesEnabled)
        nudgesEnabledChannel.value = enabled
        lock.unlock()
    }

    public var lastNudgeAtMillisStream: AsyncStream<Int64?> { lastNudgeAtChannel.stream() }
    public var currentLastNudgeAtMillis: Int64? { lastNudgeAtChannel.value }
    public func setLastNudgeAt(_ millis: Int64) async {
        lock.lock()
        defaults.set(NSNumber(value: millis), forKey: Keys.lastNudgeAt)
        lastNudgeAtChannel.value = millis
        lock.unlock()
    }

    public var themeVariantStream: AsyncStream<String?> { themeVariantChannel.stream() }
    public var currentThemeVariant: String? { themeVariantChannel.value }
    public func setThemeVariant(_ name: String?) async {
        lock.lock()
        if let name {
            defaults.set(name, forKey: Keys.themeVariant)
        } else {
            defaults.removeObject(forKey: Keys.themeVariant)
        }
        themeVariantChannel.value = name
        lock.unlock()
    }

    public var hasSavedFirstTakeStream: AsyncStream<Bool> { firstTakeSavedChannel.stream() }
    public var hasSavedFirstTake: Bool { firstTakeSavedChannel.value }
    public func markFirstTakeSaved() async {
        lock.lock()
        defaults.set(true, forKey: Keys.firstTakeSaved)
        firstTakeSavedChannel.value = true
        lock.unlock()
    }
}
