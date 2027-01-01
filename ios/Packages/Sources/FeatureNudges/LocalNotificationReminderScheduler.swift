import Foundation
import SongPadModel

#if canImport(UserNotifications)
@preconcurrency import UserNotifications
#endif

/// Pure Swift representation of a scheduled local notification request (testable without `UNUserNotificationCenter`).
public struct ScheduledNotificationPayload: Sendable, Equatable, Hashable {
    public let identifier: String
    public let title: String
    public let body: String
    public let timeIntervalSeconds: TimeInterval
    public let userInfo: [String: String]

    public init(
        identifier: String,
        title: String,
        body: String,
        timeIntervalSeconds: TimeInterval,
        userInfo: [String: String]
    ) {
        self.identifier = identifier
        self.title = title
        self.body = body
        self.timeIntervalSeconds = timeIntervalSeconds
        self.userInfo = userInfo
    }
}

public protocol NotificationCenterClient: Sendable {
    func authorizationStatusGranted() async -> Bool
    func requestAuthorizationIfNeeded() async -> Bool
    func addRequest(_ payload: ScheduledNotificationPayload) async
    func removeRequests(identifiers: [String])
    func removeRequestsMatching(songId: String?, takeId: String?) async
}

public final class UNUserNotificationCenterClient: NotificationCenterClient, Sendable {
    public init() {}

    private var canAccessNotificationCenter: Bool {
        #if canImport(UserNotifications)
        return Bundle.main.bundleIdentifier != nil
        #else
        return false
        #endif
    }

    public func authorizationStatusGranted() async -> Bool {
        #if canImport(UserNotifications)
        guard canAccessNotificationCenter else { return false }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined, .denied:
            return false
        @unknown default:
            return false
        }
        #else
        return false
        #endif
    }

    public func requestAuthorizationIfNeeded() async -> Bool {
        #if canImport(UserNotifications)
        guard canAccessNotificationCenter else { return false }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        case .notDetermined:
            return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        @unknown default:
            return false
        }
        #else
        return false
        #endif
    }

    public func addRequest(_ payload: ScheduledNotificationPayload) async {
        #if canImport(UserNotifications)
        guard canAccessNotificationCenter else { return }
        let content = UNMutableNotificationContent()
        content.title = payload.title
        content.body = payload.body
        content.sound = .default
        content.userInfo = payload.userInfo

        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: max(1.0, payload.timeIntervalSeconds),
            repeats: false
        )
        let request = UNNotificationRequest(
            identifier: payload.identifier,
            content: content,
            trigger: trigger
        )
        try? await UNUserNotificationCenter.current().add(request)
        #endif
    }

    public func removeRequests(identifiers: [String]) {
        #if canImport(UserNotifications)
        guard canAccessNotificationCenter, !identifiers.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
        #endif
    }

    public func removeRequestsMatching(songId: String?, takeId: String?) async {
        #if canImport(UserNotifications)
        guard canAccessNotificationCenter else { return }
        guard songId != nil || takeId != nil else { return }

        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        let pendingIds = pending.compactMap { request -> String? in
            let info = request.content.userInfo
            return Self.matchesTarget(info: info, songId: songId, takeId: takeId) ? request.identifier : nil
        }
        if !pendingIds.isEmpty {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: pendingIds)
        }

        let delivered = await UNUserNotificationCenter.current().deliveredNotifications()
        let deliveredIds = delivered.compactMap { notification -> String? in
            let info = notification.request.content.userInfo
            return Self.matchesTarget(info: info, songId: songId, takeId: takeId) ? notification.request.identifier : nil
        }
        if !deliveredIds.isEmpty {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: deliveredIds)
        }
        #endif
    }

    private static func matchesTarget(info: [AnyHashable: Any], songId: String?, takeId: String?) -> Bool {
        if let takeId, (info[LocalNotificationReminderScheduler.userInfoTakeIdKey] as? String) == takeId {
            return true
        }
        if let songId, (info[LocalNotificationReminderScheduler.userInfoSongIdKey] as? String) == songId {
            return true
        }
        return false
    }
}

/// Offline `UNUserNotificationCenter` implementation of `ReminderScheduler`.
/// Schedules local `UNTimeIntervalNotificationTrigger` requests with `songId`, `takeId`, and `reminderId`
/// in `userInfo`, requesting notification authorization cleanly when a reminder is created.
public final class LocalNotificationReminderScheduler: ReminderScheduler, Sendable {
    public static let identifierPrefix = "songpad.reminder."
    public static let userInfoReminderIdKey = "reminderId"
    public static let userInfoSongIdKey = "songId"
    public static let userInfoTakeIdKey = "takeId"

    private let clock: any Clock
    private let client: any NotificationCenterClient
    private let requestAuthorizationOnSchedule: Bool

    public init(
        clock: any Clock = SystemClock.shared,
        client: any NotificationCenterClient = UNUserNotificationCenterClient(),
        requestAuthorizationOnSchedule: Bool = true
    ) {
        self.clock = clock
        self.client = client
        self.requestAuthorizationOnSchedule = requestAuthorizationOnSchedule
    }

    public static func notificationIdentifier(for reminderId: String) -> String {
        "\(identifierPrefix)\(reminderId)"
    }

    public func makePayload(for reminder: ReminderItem) -> ScheduledNotificationPayload {
        let delayMs = max(Int64(1_000), reminder.dueAtMillis - clock.nowMillis())
        let interval = max(1.0, Double(delayMs) / 1000.0)
        var userInfo: [String: String] = [
            Self.userInfoReminderIdKey: reminder.id,
        ]
        if let songId = reminder.targetSongId, !songId.isEmpty {
            userInfo[Self.userInfoSongIdKey] = songId
        }
        if let takeId = reminder.targetTakeId, !takeId.isEmpty {
            userInfo[Self.userInfoTakeIdKey] = takeId
        }
        let bodyText = reminder.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "You asked to revisit this."
            : reminder.body

        return ScheduledNotificationPayload(
            identifier: Self.notificationIdentifier(for: reminder.id),
            title: reminder.title,
            body: bodyText,
            timeIntervalSeconds: interval,
            userInfo: userInfo
        )
    }

    public func schedule(_ reminder: ReminderItem) {
        Task { [self] in
            await self.scheduleAsync(reminder)
        }
    }

    @discardableResult
    public func scheduleAsync(_ reminder: ReminderItem) async -> Bool {
        let granted: Bool
        if requestAuthorizationOnSchedule {
            granted = await client.requestAuthorizationIfNeeded()
        } else {
            granted = await client.authorizationStatusGranted()
        }
        let payload = makePayload(for: reminder)
        await client.addRequest(payload)
        return granted
    }

    public func cancel(reminderId: String) {
        let ids = [Self.notificationIdentifier(for: reminderId), reminderId]
        client.removeRequests(identifiers: ids)
    }

    public func cancelForTarget(songId: String?, takeId: String?) {
        Task { [self] in
            await self.cancelForTargetAsync(songId: songId, takeId: takeId)
        }
    }

    public func cancelForTargetAsync(songId: String?, takeId: String?) async {
        await client.removeRequestsMatching(songId: songId, takeId: takeId)
    }

    public func refreshAuthorizationStatus() async -> Bool {
        await client.authorizationStatusGranted()
    }

    public func requestAuthorization() async -> Bool {
        await client.requestAuthorizationIfNeeded()
    }
}
