import Foundation
import SongPadModel

public final class FakeSettingsRepository: SettingsRepository, @unchecked Sendable {
    private let _qualityMode = CurrentValueChannel<QualityMode>(.standard)
    private let _firstSave = CurrentValueChannel<Bool>(false)
    private let _exportSeen = CurrentValueChannel<Bool>(false)
    private let _nudges = CurrentValueChannel<Bool>(true)
    private let _lastNudge = CurrentValueChannel<Int64?>(nil)
    private let _theme = CurrentValueChannel<String?>(nil)
    private let _firstTake = CurrentValueChannel<Bool>(false)

    public init() {}

    public var qualityModeStream: AsyncStream<QualityMode> { _qualityMode.stream() }
    public var currentQualityMode: QualityMode { _qualityMode.value }
    public func setQualityMode(_ mode: QualityMode) async { _qualityMode.value = mode }

    public var firstSaveDisclosureDismissedStream: AsyncStream<Bool> { _firstSave.stream() }
    public var isFirstSaveDisclosureDismissed: Bool { _firstSave.value }
    public func dismissFirstSaveDisclosure() async { _firstSave.value = true }

    public var exportDisclosureSeenStream: AsyncStream<Bool> { _exportSeen.stream() }
    public var isExportDisclosureSeen: Bool { _exportSeen.value }
    public func markExportDisclosureSeen() async { _exportSeen.value = true }

    public var nudgesEnabledStream: AsyncStream<Bool> { _nudges.stream() }
    public var areNudgesEnabled: Bool { _nudges.value }
    public func setNudgesEnabled(_ enabled: Bool) async { _nudges.value = enabled }

    public var lastNudgeAtMillisStream: AsyncStream<Int64?> { _lastNudge.stream() }
    public var currentLastNudgeAtMillis: Int64? { _lastNudge.value }
    public func setLastNudgeAt(_ millis: Int64) async { _lastNudge.value = millis }

    public var themeVariantStream: AsyncStream<String?> { _theme.stream() }
    public var currentThemeVariant: String? { _theme.value }
    public func setThemeVariant(_ name: String?) async { _theme.value = name }

    public var hasSavedFirstTakeStream: AsyncStream<Bool> { _firstTake.stream() }
    public var hasSavedFirstTake: Bool { _firstTake.value }
    public func markFirstTakeSaved() async { _firstTake.value = true }

    public var firstTakeSaved: Bool { _firstTake.value }
}
