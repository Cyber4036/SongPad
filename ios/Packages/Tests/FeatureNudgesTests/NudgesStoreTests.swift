import FeatureNudges
import SongPadDataTesting
import SongPadModel
import XCTest

private final class FakeNotificationCenterClient: NotificationCenterClient, @unchecked Sendable {
    private let lock = NSLock()
    private var _authorizationGranted = true
    private var _authorizationRequests = 0
    private var _addedPayloads: [ScheduledNotificationPayload] = []
    private var _removedIdentifiers: [String] = []
    private var _removedTargetMatches: [(songId: String?, takeId: String?)] = []

    var authorizationRequests: Int {
        lock.lock()
        defer { lock.unlock() }
        return _authorizationRequests
    }

    var addedPayloads: [ScheduledNotificationPayload] {
        lock.lock()
        defer { lock.unlock() }
        return _addedPayloads
    }

    var removedIdentifiers: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _removedIdentifiers
    }

    func authorizationStatusGranted() async -> Bool {
        syncAuthorizationStatusGranted()
    }

    func requestAuthorizationIfNeeded() async -> Bool {
        syncRequestAuthorizationIfNeeded()
    }

    func addRequest(_ payload: ScheduledNotificationPayload) async {
        syncAddRequest(payload)
    }

    func removeRequests(identifiers: [String]) {
        lock.lock()
        _removedIdentifiers.append(contentsOf: identifiers)
        _addedPayloads.removeAll { identifiers.contains($0.identifier) }
        lock.unlock()
    }

    func removeRequestsMatching(songId: String?, takeId: String?) async {
        syncRemoveRequestsMatching(songId: songId, takeId: takeId)
    }

    private func syncAuthorizationStatusGranted() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return _authorizationGranted
    }

    private func syncRequestAuthorizationIfNeeded() -> Bool {
        lock.lock()
        _authorizationRequests += 1
        let granted = _authorizationGranted
        lock.unlock()
        return granted
    }

    private func syncAddRequest(_ payload: ScheduledNotificationPayload) {
        lock.lock()
        _addedPayloads.append(payload)
        lock.unlock()
    }

    private func syncRemoveRequestsMatching(songId: String?, takeId: String?) {
        lock.lock()
        _removedTargetMatches.append((songId: songId, takeId: takeId))
        _addedPayloads.removeAll { payload in
            if let takeId, payload.userInfo[LocalNotificationReminderScheduler.userInfoTakeIdKey] == takeId {
                return true
            }
            if let songId, payload.userInfo[LocalNotificationReminderScheduler.userInfoSongIdKey] == songId {
                return true
            }
            return false
        }
        lock.unlock()
    }
}

private final class RecordingReminderScheduler: ReminderScheduler, @unchecked Sendable {
    private let lock = NSLock()
    private var _scheduled: [ReminderItem] = []
    private var _cancelledIds: [String] = []
    private var _cancelledTargets: [(songId: String?, takeId: String?)] = []

    var scheduled: [ReminderItem] {
        lock.lock()
        defer { lock.unlock() }
        return _scheduled
    }

    var cancelledIds: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _cancelledIds
    }

    func schedule(_ reminder: ReminderItem) {
        lock.lock()
        _scheduled.append(reminder)
        lock.unlock()
    }

    func cancel(reminderId: String) {
        lock.lock()
        _cancelledIds.append(reminderId)
        lock.unlock()
    }

    func cancelForTarget(songId: String?, takeId: String?) {
        lock.lock()
        _cancelledTargets.append((songId: songId, takeId: takeId))
        lock.unlock()
    }
}

final class NudgesStoreTests: XCTestCase {
    private var memory: InMemoryStore!
    private var nudges: FakeNudgeRepository!
    private var songs: FakeSongRepository!
    private var settings: FakeSettingsRepository!
    private var scheduler: RecordingReminderScheduler!

    override func setUp() {
        super.setUp()
        memory = InMemoryStore()
        nudges = FakeNudgeRepository(store: memory)
        songs = FakeSongRepository(store: memory)
        settings = FakeSettingsRepository()
        scheduler = RecordingReminderScheduler()
    }

    func testLocalNotificationSchedulerRequestsAuthAndPopulatesUserInfo() async {
        let client = FakeNotificationCenterClient()
        let scheduler = LocalNotificationReminderScheduler(
            clock: memory.clock,
            client: client,
            requestAuthorizationOnSchedule: true
        )

        let now = memory.clock.nowMillis()
        let dueAt = now + ReminderPreset.tomorrow.offsetMillis
        let reminder = ReminderItem(
            id: "rem-1",
            targetSongId: "song-42",
            targetTakeId: "take-9",
            title: "Reminder: \"Midnight\"",
            body: "Revisit tomorrow.",
            dueAtMillis: dueAt,
            preset: .tomorrow,
            isDue: false,
            isRead: false,
            meta: .create(now: now)
        )

        let granted = await scheduler.scheduleAsync(reminder)
        XCTAssertTrue(granted)
        XCTAssertEqual(client.authorizationRequests, 1)
        let payloads = client.addedPayloads
        XCTAssertEqual(payloads.count, 1)

        let payload = payloads[0]
        XCTAssertEqual(payload.identifier, "songpad.reminder.rem-1")
        XCTAssertEqual(payload.title, "Reminder: \"Midnight\"")
        XCTAssertEqual(payload.timeIntervalSeconds, 86_400, accuracy: 1.0)
        XCTAssertEqual(payload.userInfo["reminderId"], "rem-1")
        XCTAssertEqual(payload.userInfo["songId"], "song-42")
        XCTAssertEqual(payload.userInfo["takeId"], "take-9")

        scheduler.cancel(reminderId: "rem-1")
        XCTAssertTrue(client.removedIdentifiers.contains("songpad.reminder.rem-1"))
        XCTAssertTrue(client.addedPayloads.isEmpty)

        _ = await scheduler.scheduleAsync(reminder)
        XCTAssertEqual(client.addedPayloads.count, 1)
        await scheduler.cancelForTargetAsync(songId: "song-42", takeId: nil)
        XCTAssertTrue(client.addedPayloads.isEmpty)
    }

    func testCreateCancelAndMarkAllReadReminders() async {
        let memory = self.memory!
        let nudgesRepo = self.nudges!
        let songsRepo = self.songs!
        let settingsRepo = self.settings!
        let scheduler = self.scheduler!

        let song = try! await songsRepo.create(name: "Neon Rain").get()
        let store = await MainActor.run {
            let s = NudgesStore(
                nudges: nudgesRepo,
                settings: settingsRepo,
                clock: memory.clock,
                reminderScheduler: scheduler,
                autoStart: false
            )
            s.start()
            return s
        }
        defer { Task { @MainActor in store.stop() } }

        let created = await store.createReminder(
            title: "Neon Rain",
            preset: .laterToday,
            songId: song.id
        )
        XCTAssertNotNil(created)
        XCTAssertEqual(scheduler.scheduled.count, 1)
        XCTAssertEqual(scheduler.scheduled[0].preset, .laterToday)
        let scheduledCount = await MainActor.run { store.summary.scheduledReminders.count }
        XCTAssertEqual(scheduledCount, 1)

        // Advance clock past 4h so reminder becomes due.
        memory.clock.advance(by: ReminderPreset.laterToday.offsetMillis + 1_000)
        await MainActor.run {
            store.refreshNow()
            XCTAssertEqual(store.summary.dueReminders.count, 1)
            XCTAssertEqual(store.summary.unreadDueCount, 1)
        }

        await store.markAllRead()
        XCTAssertTrue(scheduler.cancelledIds.contains(created!.id))
        let unreadAfter = await MainActor.run { store.summary.unreadDueCount }
        XCTAssertEqual(unreadAfter, 0)

        // Custom standalone reminder and explicit cancel.
        let custom = await store.createCustomReminder(title: "Write bridge", preset: .in3Days)
        XCTAssertNotNil(custom)
        await store.clearReminder(custom!.id)
        XCTAssertTrue(scheduler.cancelledIds.contains(custom!.id))
        XCTAssertTrue(memory.nudges.value[custom!.id]?.isRead == true)
    }

    func testMissingTargetHandlingAndStaleTargetFiltering() async {
        let memory = self.memory!
        let nudgesRepo = self.nudges!
        let songsRepo = self.songs!
        let settingsRepo = self.settings!
        let scheduler = self.scheduler!

        let song = try! await songsRepo.create(name: "Temp Song").get()
        let store = await MainActor.run {
            let s = NudgesStore(
                nudges: nudgesRepo,
                settings: settingsRepo,
                clock: memory.clock,
                reminderScheduler: scheduler,
                autoStart: false
            )
            s.start()
            return s
        }
        defer { Task { @MainActor in store.stop() } }

        let targetReminder = await store.createReminder(
            title: "Temp Song",
            preset: .tomorrow,
            songId: song.id
        )
        let standaloneReminder = await store.createCustomReminder(
            title: "Hum chorus melody",
            preset: .laterToday
        )
        XCTAssertNotNil(targetReminder)
        XCTAssertNotNil(standaloneReminder)

        // Soft-delete target song (simulating deletion before reminder tap).
        _ = await songsRepo.softDelete(songId: song.id)

        await store.openReminder(targetReminder!)
        await MainActor.run {
            if case .targetUnavailable(_, let missingNudge, _) = store.state {
                XCTAssertEqual(missingNudge.id, targetReminder!.id)
            } else {
                XCTFail("Expected .targetUnavailable, got \(store.state)")
            }
            XCTAssertNil(store.pendingNavigation)

            store.dismissUnavailable(goToLibrary: true)
            XCTAssertEqual(store.pendingNavigation, .library)
            store.consumeNavigation()
        }

        // Create another reminder whose target goes missing and prune stale targets gracefully.
        let song2 = try! await songsRepo.create(name: "Deleted Later").get()
        let staleReminder = await store.createReminder(
            title: "Deleted Later",
            preset: .tomorrow,
            songId: song2.id
        )
        XCTAssertNotNil(staleReminder)
        nudgesRepo.missingTargets.insert(song2.id)

        let pruned = await store.pruneStaleTargets()
        XCTAssertEqual(pruned, 1)
        XCTAssertTrue(scheduler.cancelledIds.contains(staleReminder!.id))
        XCTAssertTrue(memory.nudges.value[staleReminder!.id]?.isRead == true)
        // Standalone custom reminder remains active & unread.
        XCTAssertFalse(memory.nudges.value[standaloneReminder!.id]?.isRead ?? true)

        // Tapping standalone reminder routes gracefully to .library without .targetUnavailable.
        await store.openReminder(standaloneReminder!)
        let nav = await MainActor.run { store.pendingNavigation }
        XCTAssertEqual(nav, .library)
    }

    func testDisabledToggleKeepsHistoryVisibleAndSoftDeletedNudgesAreFiltered() async {
        let memory = self.memory!
        let nudgesRepo = self.nudges!
        let settingsRepo = self.settings!
        let scheduler = self.scheduler!

        let store = await MainActor.run {
            let s = NudgesStore(
                nudges: nudgesRepo,
                settings: settingsRepo,
                clock: memory.clock,
                reminderScheduler: scheduler,
                autoStart: false
            )
            s.start()
            return s
        }
        defer { Task { @MainActor in store.stop() } }

        let reminder = await store.createCustomReminder(title: "Keep me", preset: .tomorrow)
        XCTAssertNotNil(reminder)

        await store.setEnabled(false)
        await MainActor.run {
            XCTAssertNil(store.pendingNavigation)
            if case .disabled(_, let summary) = store.state {
                XCTAssertEqual(summary.reminders.map(\.id), [reminder!.id])
            } else {
                XCTFail("Expected .disabled state, got \(store.state)")
            }
        }

        // Soft-delete the nudge row directly and confirm it is filtered out.
        memory.nudges.update { current in
            var copy = current
            if var existing = copy[reminder!.id] {
                existing.meta = existing.meta.softDeleted(now: memory.clock.nowMillis())
                copy[reminder!.id] = existing
            }
            return copy
        }
        try? await Task.sleep(nanoseconds: 50_000_000)
        await MainActor.run {
            if case .disabled(_, let summary) = store.state {
                XCTAssertTrue(summary.reminders.isEmpty)
            } else {
                XCTFail("Expected .disabled with empty summary, got \(store.state)")
            }
        }
    }

    func testNudgeCopyCoversAllKindsAndPresets() {
        for kind in NudgeKind.allCases {
            let copy = NudgeCopy.forCandidate(
                NudgeCandidate(kind: kind, targetSongId: "s1", targetTakeId: nil, songName: "Song")
            )
            XCTAssertFalse(copy.title.isEmpty)
            XCTAssertFalse(copy.body.isEmpty)
            XCTAssertFalse(copy.body.localizedCaseInsensitiveContains("you haven't"))
            XCTAssertFalse(copy.body.localizedCaseInsensitiveContains("overdue"))
        }

        for preset in ReminderPreset.allCases {
            let songCopy = NudgeCopy.forReminder(targetName: "Midnight", isTake: false, preset: preset)
            XCTAssertTrue(songCopy.title.contains("Midnight"))
            XCTAssertFalse(songCopy.body.isEmpty)

            let takeCopy = NudgeCopy.forReminder(targetName: nil, isTake: true, preset: preset)
            XCTAssertEqual(takeCopy.title, "Take reminder")
            XCTAssertFalse(takeCopy.body.isEmpty)
        }
    }
}
