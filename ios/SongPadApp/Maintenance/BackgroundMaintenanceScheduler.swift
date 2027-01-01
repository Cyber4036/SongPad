#if canImport(BackgroundTasks)
@preconcurrency import BackgroundTasks
#endif
import Foundation
import SongPadData
import SongPadModel

/// Registers and schedules `BGProcessingTaskRequest` maintenance jobs (`PurgeTask` and
/// `OrphanCleanupTask`) and runs an opportunistic launch/foreground sweep.
public final class BackgroundMaintenanceScheduler: @unchecked Sendable {
    public static let purgeTaskIdentifier = "com.songpad.app.maintenance.purge"
    public static let orphanCleanupTaskIdentifier = "com.songpad.app.maintenance.orphanCleanup"
    private static let lastRunDefaultsKey = "songpad.maintenance.last_run_ms"
    private static let minIntervalMs: Int64 = 12 * 60 * 60 * 1000

    private let purgeTask: PurgeTask
    private let orphanCleanupTask: OrphanCleanupTask
    private let defaults: UserDefaults
    private let clock: any Clock
    private let logger: any Logger
    private let lock = NSLock()
    private var registered = false
    private var runningOpportunistic = false

    public init(
        purgeTask: PurgeTask,
        orphanCleanupTask: OrphanCleanupTask,
        defaults: UserDefaults = .standard,
        clock: any Clock = SystemClock.shared,
        logger: any Logger = NoopLogger.shared
    ) {
        self.purgeTask = purgeTask
        self.orphanCleanupTask = orphanCleanupTask
        self.defaults = defaults
        self.clock = clock
        self.logger = logger
    }

    public func registerAndSchedule() {
        #if canImport(BackgroundTasks) && !os(macOS)
        guard Bundle.main.bundleIdentifier != nil else { return }

        lock.lock()
        let alreadyRegistered = registered
        if !alreadyRegistered {
            registered = true
        }
        lock.unlock()

        if !alreadyRegistered {
            BGTaskScheduler.shared.register(
                forTaskWithIdentifier: Self.purgeTaskIdentifier,
                using: nil
            ) { [weak self] task in
                guard let processingTask = task as? BGProcessingTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                self?.handlePurgeTask(processingTask)
            }

            BGTaskScheduler.shared.register(
                forTaskWithIdentifier: Self.orphanCleanupTaskIdentifier,
                using: nil
            ) { [weak self] task in
                guard let processingTask = task as? BGProcessingTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                self?.handleOrphanTask(processingTask)
            }
        }

        schedulePurge()
        scheduleOrphanCleanup()
        #endif
    }

    public func runOpportunisticCheckIfNeeded(force: Bool = false) {
        guard beginOpportunisticRun(force: force) else { return }

        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            defer {
                self.endOpportunisticRun()
            }
            do {
                _ = try await self.purgeTask.run()
                _ = try await self.orphanCleanupTask.run()
                self.recordLastRunNow()
            } catch {
                self.logger.w("Maintenance", "Opportunistic maintenance failed", error: error)
            }
        }
    }

    private func beginOpportunisticRun(force: Bool) -> Bool {
        let now = clock.nowMillis()
        lock.lock()
        defer { lock.unlock() }
        let lastRun = (defaults.object(forKey: Self.lastRunDefaultsKey) as? NSNumber)?.int64Value ?? 0
        if runningOpportunistic || (!force && (now - lastRun) < Self.minIntervalMs) {
            return false
        }
        runningOpportunistic = true
        return true
    }

    private func endOpportunisticRun() {
        lock.lock()
        runningOpportunistic = false
        lock.unlock()
    }

    private func recordLastRunNow() {
        let now = clock.nowMillis()
        lock.lock()
        defaults.set(NSNumber(value: now), forKey: Self.lastRunDefaultsKey)
        lock.unlock()
    }

    private func schedulePurge() {
        #if canImport(BackgroundTasks) && !os(macOS)
        let request = BGProcessingTaskRequest(identifier: Self.purgeTaskIdentifier)
        request.requiresNetworkConnectivity = false
        request.requiresExternalPower = false
        request.earliestBeginDate = Date(timeIntervalSinceNow: 24 * 60 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            logger.d("Maintenance", "Could not submit purge BGProcessingTask: \(error.localizedDescription)")
        }
        #endif
    }

    private func scheduleOrphanCleanup() {
        #if canImport(BackgroundTasks) && !os(macOS)
        let request = BGProcessingTaskRequest(identifier: Self.orphanCleanupTaskIdentifier)
        request.requiresNetworkConnectivity = false
        request.requiresExternalPower = false
        request.earliestBeginDate = Date(timeIntervalSinceNow: 24 * 60 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            logger.d("Maintenance", "Could not submit orphanCleanup BGProcessingTask: \(error.localizedDescription)")
        }
        #endif
    }

    #if canImport(BackgroundTasks) && !os(macOS)
    private func handlePurgeTask(_ bgTask: BGProcessingTask) {
        schedulePurge()
        let work = Task.detached(priority: .utility) { [purgeTask] in
            try await purgeTask.run()
        }
        bgTask.expirationHandler = {
            work.cancel()
        }
        let taskBox = ProcessingTaskBox(bgTask)
        Task {
            do {
                _ = try await work.value
                taskBox.task.setTaskCompleted(success: true)
            } catch {
                taskBox.task.setTaskCompleted(success: false)
            }
        }
    }

    private func handleOrphanTask(_ bgTask: BGProcessingTask) {
        scheduleOrphanCleanup()
        let work = Task.detached(priority: .utility) { [orphanCleanupTask] in
            try await orphanCleanupTask.run()
        }
        bgTask.expirationHandler = {
            work.cancel()
        }
        let taskBox = ProcessingTaskBox(bgTask)
        Task {
            do {
                _ = try await work.value
                taskBox.task.setTaskCompleted(success: true)
            } catch {
                taskBox.task.setTaskCompleted(success: false)
            }
        }
    }
    #endif
}

#if canImport(BackgroundTasks) && !os(macOS)
private final class ProcessingTaskBox: @unchecked Sendable {
    let task: BGProcessingTask

    init(_ task: BGProcessingTask) {
        self.task = task
    }
}
#endif
