import Foundation
import Observation
import SongPadModel

public enum NudgesState: Sendable, Equatable {
    case loading
    case empty
    case active(history: [Nudge], notificationsGranted: Bool, summary: ReminderSummary)
    /// Toggle is off; scheduled and past reminders remain visible so nothing is lost.
    case disabled(history: [Nudge], summary: ReminderSummary)
    /// User tapped a reminder whose Song or Take was deleted — screen offers opening Library.
    case targetUnavailable(history: [Nudge], nudge: Nudge, summary: ReminderSummary)
}

public enum NudgeNavigation: Sendable, Equatable, Hashable, Identifiable {
    case song(String)
    case take(String)
    case library
    case requestNotificationPermission

    public var id: String {
        switch self {
        case .song(let id): return "song:\(id)"
        case .take(let id): return "take:\(id)"
        case .library: return "library"
        case .requestNotificationPermission: return "permission"
        }
    }
}

@MainActor
@Observable
public final class NudgesStore {
    private let nudges: any NudgeRepository
    private let settings: any SettingsRepository
    private let clock: any Clock
    private let reminderScheduler: (any ReminderScheduler)?

    public private(set) var state: NudgesState = .loading
    public private(set) var summary: ReminderSummary = ReminderSummary()
    public private(set) var pendingNavigation: NudgeNavigation?

    public var isShowingTargetUnavailable: Bool {
        get {
            if case .targetUnavailable = state { return true }
            return false
        }
        set {
            if !newValue {
                dismissUnavailable(goToLibrary: false)
            }
        }
    }

    private var latestHistory: [Nudge] = []
    private var nudgesEnabled: Bool = true
    private var notificationsGranted: Bool = true
    private var unavailableNudge: Nudge?
    private var observationTask: Task<Void, Never>?

    public init(
        nudges: any NudgeRepository,
        settings: any SettingsRepository,
        clock: any Clock = SystemClock.shared,
        reminderScheduler: (any ReminderScheduler)? = nil,
        autoStart: Bool = true
    ) {
        self.nudges = nudges
        self.settings = settings
        self.clock = clock
        self.reminderScheduler = reminderScheduler
        self.nudgesEnabled = settings.areNudgesEnabled
        if autoStart {
            start()
        }
    }

    public func start() {
        guard observationTask == nil else { return }
        let nudgesRepo = self.nudges
        let settingsRepo = self.settings
        observationTask = Task { [weak self] in
            await withTaskGroup(of: Void.self) { group in
                group.addTask { [weak self] in
                    for await history in nudgesRepo.observeHistory() {
                        if Task.isCancelled { break }
                        await self?.applyHistory(history)
                    }
                }
                group.addTask { [weak self] in
                    for await enabled in settingsRepo.nudgesEnabledStream {
                        if Task.isCancelled { break }
                        await self?.applyEnabled(enabled)
                    }
                }
            }
        }
    }

    public func stop() {
        observationTask?.cancel()
        observationTask = nil
    }

    public func setNotificationPermission(_ granted: Bool) {
        guard notificationsGranted != granted else { return }
        notificationsGranted = granted
        recomputeState()
    }

    public func setEnabled(_ enabled: Bool) async {
        await settings.setNudgesEnabled(enabled)
        nudgesEnabled = enabled
        recomputeState()
        if enabled {
            pendingNavigation = .requestNotificationPermission
        }
    }

    @discardableResult
    public func createReminder(
        title: String,
        preset: ReminderPreset,
        songId: String? = nil,
        takeId: String? = nil,
        message: String? = nil
    ) async -> ReminderItem? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return nil }

        let now = clock.nowMillis()
        let dueAtMillis = now + preset.offsetMillis
        let defaultMessage: String
        switch preset {
        case .laterToday: defaultMessage = "Reminder set for later today."
        case .tomorrow: defaultMessage = "Reminder set for tomorrow."
        case .in3Days: defaultMessage = "Reminder set for 3 days from now."
        }
        let bodyMessage = message?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedMessage = (bodyMessage?.isEmpty == false) ? bodyMessage! : defaultMessage
        let encodedBody = ReminderCodec.encodeBody(
            dueAtMillis: dueAtMillis,
            preset: preset,
            message: resolvedMessage
        )
        let candidate = NudgeCandidate(
            kind: .userReminder,
            targetSongId: songId,
            targetTakeId: takeId,
            songName: cleanTitle
        )
        let result = await nudges.record(candidate: candidate, title: cleanTitle, body: encodedBody)
        guard case .success(let recorded) = result else {
            return nil
        }

        let item = ReminderCodec.toReminderItem(nudge: recorded, nowMillis: now)
        reminderScheduler?.schedule(item)
        if !latestHistory.contains(where: { $0.id == recorded.id }) {
            latestHistory.insert(recorded, at: 0)
            recomputeState()
        }
        return item
    }

    @discardableResult
    public func createCustomReminder(title: String, preset: ReminderPreset) async -> ReminderItem? {
        await createReminder(title: title, preset: preset, songId: nil, takeId: nil, message: nil)
    }

    public func clearReminder(_ reminderId: String) async {
        reminderScheduler?.cancel(reminderId: reminderId)
        _ = await nudges.markRead(nudgeId: reminderId)
        if let idx = latestHistory.firstIndex(where: { $0.id == reminderId }) {
            latestHistory[idx].isRead = true
            recomputeState()
        }
    }

    public func cancelReminder(_ reminderId: String) async {
        await clearReminder(reminderId)
    }

    public func markAllRead() async {
        let unreadDue = summary.dueReminders.filter { !$0.isRead }
        for item in unreadDue {
            reminderScheduler?.cancel(reminderId: item.id)
            _ = await nudges.markRead(nudgeId: item.id)
            if let idx = latestHistory.firstIndex(where: { $0.id == item.id }) {
                latestHistory[idx].isRead = true
            }
        }
        recomputeState()
    }

    public func open(_ nudge: Nudge) async {
        await openTarget(
            id: nudge.id,
            songId: nudge.targetSongId,
            takeId: nudge.targetTakeId,
            fallbackNudge: nudge
        )
    }

    public func openReminder(_ reminder: ReminderItem) async {
        let fallbackNudge = Nudge(
            id: reminder.id,
            targetSongId: reminder.targetSongId,
            targetTakeId: reminder.targetTakeId,
            kind: .userReminder,
            title: reminder.title,
            body: reminder.body,
            isRead: true,
            meta: reminder.meta
        )
        await openTarget(
            id: reminder.id,
            songId: reminder.targetSongId,
            takeId: reminder.targetTakeId,
            fallbackNudge: fallbackNudge
        )
    }

    public func dismissUnavailable(goToLibrary: Bool) {
        unavailableNudge = nil
        recomputeState()
        if goToLibrary {
            pendingNavigation = .library
        }
    }

    public func consumeNavigation() {
        pendingNavigation = nil
    }

    /// Filters and cancels reminders whose target Song or Take no longer exists.
    /// Standalone custom reminders (`targetSongId == nil && targetTakeId == nil`) are preserved.
    @discardableResult
    public func pruneStaleTargets() async -> Int {
        var pruned = 0
        for index in latestHistory.indices {
            let nudge = latestHistory[index]
            guard !nudge.meta.deleted, !nudge.isRead else { continue }
            let isStandalone = nudge.targetSongId == nil && nudge.targetTakeId == nil
            guard !isStandalone else { continue }
            let exists = await nudges.targetExists(songId: nudge.targetSongId, takeId: nudge.targetTakeId)
            if !exists {
                reminderScheduler?.cancel(reminderId: nudge.id)
                _ = await nudges.markRead(nudgeId: nudge.id)
                latestHistory[index].isRead = true
                pruned += 1
            }
        }
        if pruned > 0 {
            recomputeState()
        }
        return pruned
    }

    /// Forces a recomputation using the current clock (useful in tests after advancing `FakeClock`).
    public func refreshNow() {
        recomputeState()
    }

    // MARK: - Private Helpers

    private func openTarget(
        id: String,
        songId: String?,
        takeId: String?,
        fallbackNudge: Nudge
    ) async {
        reminderScheduler?.cancel(reminderId: id)
        _ = await nudges.markRead(nudgeId: id)
        if let idx = latestHistory.firstIndex(where: { $0.id == id }) {
            latestHistory[idx].isRead = true
        }

        let isStandalone = (songId == nil && takeId == nil)
        if isStandalone {
            recomputeState()
            pendingNavigation = .library
            return
        }

        let exists = await nudges.targetExists(songId: songId, takeId: takeId)
        if !exists {
            unavailableNudge = fallbackNudge
            recomputeState()
            return
        }

        recomputeState()
        if let takeId {
            pendingNavigation = .take(takeId)
        } else if let songId {
            pendingNavigation = .song(songId)
        } else {
            pendingNavigation = .library
        }
    }

    private func applyHistory(_ history: [Nudge]) {
        latestHistory = history.filter { !$0.meta.deleted }
        recomputeState()
    }

    private func applyEnabled(_ enabled: Bool) {
        nudgesEnabled = enabled
        recomputeState()
    }

    private func recomputeState() {
        let now = clock.nowMillis()
        let computedSummary = ReminderCodec.summarize(nudges: latestHistory, nowMillis: now)
        summary = computedSummary

        if let unavailableNudge {
            state = .targetUnavailable(history: latestHistory, nudge: unavailableNudge, summary: computedSummary)
        } else if !nudgesEnabled {
            state = .disabled(history: latestHistory, summary: computedSummary)
        } else if computedSummary.reminders.isEmpty && latestHistory.isEmpty {
            state = .empty
        } else {
            state = .active(
                history: latestHistory,
                notificationsGranted: notificationsGranted,
                summary: computedSummary
            )
        }
    }
}
