import Foundation
import SongPadModel

#if canImport(UIKit) && !os(watchOS)
import UIKit
#endif

/// Schedules unique background transcodes (`TRANSCODING -> READY`), wrapping execution in
/// `UIApplication.beginBackgroundTask` on iOS and deleting `audio.pcm` only after output verification.
public final class TranscodeSchedulerImpl: TranscodeScheduler, @unchecked Sendable {
    private let takes: any TakeRepository
    private let files: any TakeFileStore
    private let settings: any SettingsRepository
    private let transcoder: ExtAudioFileTranscoder

    private let lock = NSLock()
    private var inFlightTasks: [String: Task<Void, Never>] = [:]

    public init(
        takes: any TakeRepository,
        files: any TakeFileStore,
        settings: any SettingsRepository,
        transcoder: ExtAudioFileTranscoder = ExtAudioFileTranscoder()
    ) {
        self.takes = takes
        self.files = files
        self.settings = settings
        self.transcoder = transcoder
    }

    public func enqueue(takeId: String) {
        _ = getOrCreateTask(takeId: takeId)
    }

    public func transcodeNow(takeId: String) async {
        let task = getOrCreateTask(takeId: takeId)
        await task.value
    }

    private func getOrCreateTask(takeId: String) -> Task<Void, Never> {
        lock.lock()
        defer { lock.unlock() }
        if let existing = inFlightTasks[takeId] {
            return existing
        }
        let task = Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            await self.runTranscode(takeId: takeId)
        }
        inFlightTasks[takeId] = task
        return task
    }

    private func runTranscode(takeId: String) async {
        let bgTaskId = await beginBackgroundTask(name: "songpad-transcode-\(takeId)")
        defer {
            lock.lock()
            inFlightTasks.removeValue(forKey: takeId)
            lock.unlock()
            Task { @MainActor in
                Self.endBackgroundTask(bgTaskId)
            }
        }

        guard let take = await takes.getTake(takeId: takeId) else { return }
        if take.status == .ready { return }

        let pcmRel = TakePaths.pcm(takeId)
        let pcmURL = files.fileURL(for: pcmRel)
        let pcmSize = files.size(pcmRel)
        guard FileManager.default.fileExists(atPath: pcmURL.path), pcmSize > 0 else {
            _ = await takes.markFailed(takeId: takeId)
            return
        }

        let mode: QualityMode
        if let mime = take.audio?.mimeType, mime == AudioFormat.mimeFlac {
            mode = .lossless
        } else if let mime = take.audio?.mimeType, mime == AudioFormat.mimeM4a {
            mode = .standard
        } else {
            mode = settings.currentQualityMode
        }

        let targetRel = TakePaths.stored(takeId, mode)
        let targetURL = files.fileURL(for: targetRel)

        do {
            let output = try transcoder.transcode(pcmURL: pcmURL, mode: mode, destinationURL: targetURL)
            guard ExtAudioFileTranscoder.verify(output: output, pcmBytes: pcmSize) else {
                try? FileManager.default.removeItem(at: targetURL)
                _ = await takes.markFailed(takeId: takeId)
                return
            }

            let markResult = await takes.markTranscoded(
                takeId: takeId,
                storedRelativePath: targetRel,
                mimeType: output.mimeType,
                byteSize: output.byteSize
            )
            if case .success = markResult {
                try? FileManager.default.removeItem(at: pcmURL)
            }
        } catch {
            try? FileManager.default.removeItem(at: targetURL)
            _ = await takes.markFailed(takeId: takeId)
        }
    }

    @MainActor
    private func beginBackgroundTask(name: String) -> UInt {
        #if canImport(UIKit) && !os(watchOS)
        let id = UIApplication.shared.beginBackgroundTask(withName: name) {
            // Expiration handler: transcode checks are idempotent and keeps audio.pcm intact until verified.
        }
        return id.rawValue
        #else
        return 0
        #endif
    }

    @MainActor
    private static func endBackgroundTask(_ rawId: UInt) {
        #if canImport(UIKit) && !os(watchOS)
        let id = UIBackgroundTaskIdentifier(rawValue: rawId)
        if id != .invalid {
            UIApplication.shared.endBackgroundTask(id)
        }
        #endif
    }
}
