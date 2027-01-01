import Foundation
import SongPadAudio
import SongPadModel

public enum ExportJobStatus: Sendable {
    case queued
    case running(progress: Float, item: String?)
    case done(fileURL: URL, fileName: String, byteSize: Int64, mimeType: String)
    case failed(error: any DomainError)
    case cancelled
}

public protocol ExportJobRunner: Sendable {
    func start(request: ExportRequest) -> AsyncStream<ExportJobStatus>
    func cancel(request: ExportRequest)
}

public struct ExportEncoders: Sendable {
    public let wav: WavExportEncoder
    public let stored: StoredCopyExportEncoder
    public let mp3: Mp3ExportEncoder

    public init(
        wav: WavExportEncoder,
        stored: StoredCopyExportEncoder,
        mp3: Mp3ExportEncoder
    ) {
        self.wav = wav
        self.stored = stored
        self.mp3 = mp3
    }

    public init(fileStore: any TakeFileStore) {
        let decoder = PcmDecoder(fileStore: fileStore)
        self.wav = WavExportEncoder(decoder: decoder)
        self.stored = StoredCopyExportEncoder(fileStore: fileStore)
        self.mp3 = Mp3ExportEncoder(decoder: decoder)
    }

    public func availability(for format: ExportAudioFormat) -> ExportError? {
        switch format {
        case .mp3:
            return mp3.isAvailable ? nil : .encoderUnavailable(format: "MP3")
        case .stored, .wav:
            return nil
        }
    }

    public func encoder(for format: ExportAudioFormat, source: ExportSource) -> any AudioExportEncoder {
        switch format {
        case .stored:
            return source.mimeType == AudioFormat.mimeRawPcm ? wav : stored
        case .wav:
            return wav
        case .mp3:
            return mp3
        }
    }

    /// WAV zips well and uses DEFLATE; already-compressed formats (M4A/FLAC/MP3) are STORED.
    public func isStoredInArchive(for format: ExportAudioFormat, source: ExportSource) -> Bool {
        switch format {
        case .wav:
            return false
        case .mp3:
            return true
        case .stored:
            return source.mimeType != AudioFormat.mimeRawPcm
        }
    }
}

/// Runs exports in `tmpDir()`, supports cooperative cancellation, cleans staging on exit,
/// and confines `SongBundleWriter` / `ZIPFoundation.Archive` inside synchronous scopes.
public final class LocalExportJobRunner: ExportJobRunner, @unchecked Sendable {
    public static let generator = "SongPad/1.0"

    private let songs: any SongRepository
    private let resolver: any ExportSourceResolver
    private let files: any TakeFileStore
    private let encoders: ExportEncoders
    private let clock: any Clock
    private let bundleWriter: SongBundleWriter

    private let lock = NSLock()
    private var activeTasks: [String: Task<Void, Never>] = [:]
    private var cancellationFlags: [String: CancellationFlag] = [:]

    public init(
        songs: any SongRepository,
        resolver: any ExportSourceResolver,
        files: any TakeFileStore,
        encoders: ExportEncoders? = nil,
        clock: any Clock = SystemClock.shared,
        bundleWriter: SongBundleWriter = SongBundleWriter()
    ) {
        self.songs = songs
        self.resolver = resolver
        self.files = files
        self.encoders = encoders ?? ExportEncoders(fileStore: files)
        self.clock = clock
        self.bundleWriter = bundleWriter
    }

    public func start(request: ExportRequest) -> AsyncStream<ExportJobStatus> {
        let key = Self.jobKey(for: request)
        cancel(request: request)

        let flag = CancellationFlag()
        return AsyncStream { continuation in
            continuation.yield(.queued)
            let task = Task.detached(priority: .userInitiated) { [self] in
                await self.execute(request: request, flag: flag, continuation: continuation)
                self.removeJob(key: key)
                continuation.finish()
            }
            self.registerJob(key: key, task: task, flag: flag)
            continuation.onTermination = { [weak self] _ in
                flag.cancel()
                task.cancel()
                self?.removeJob(key: key)
            }
        }
    }

    public func cancel(request: ExportRequest) {
        let key = Self.jobKey(for: request)
        lock.lock()
        let flag = cancellationFlags[key]
        let task = activeTasks[key]
        lock.unlock()
        flag?.cancel()
        task?.cancel()
    }

    private func registerJob(key: String, task: Task<Void, Never>, flag: CancellationFlag) {
        lock.lock()
        activeTasks[key] = task
        cancellationFlags[key] = flag
        lock.unlock()
    }

    private func removeJob(key: String) {
        lock.lock()
        activeTasks.removeValue(forKey: key)
        cancellationFlags.removeValue(forKey: key)
        lock.unlock()
    }

    private func execute(
        request: ExportRequest,
        flag: CancellationFlag,
        continuation: AsyncStream<ExportJobStatus>.Continuation
    ) async {
        if request.mode != .lyricsOnly && request.mode != .midiOnly {
            if let unavailable = encoders.availability(for: request.audioFormat) {
                continuation.yield(.failed(error: unavailable))
                return
            }
        }

        guard let detail = await songs.observeSong(songId: request.songId).firstValue() ?? nil else {
            continuation.yield(.failed(error: ExportError.io(detail: "Song not found")))
            return
        }

        let planner = ExportPlanner(resolver: resolver, clock: clock)
        let plan = await planner.plan(detail: detail, request: request)
        let hasSections = !(detail.lyrics?.sections.isEmpty ?? true)
        let hasNotes = !detail.notes.isEmpty
        if plan.takes.isEmpty && (!plan.includeText || (!hasSections && !hasNotes)) {
            continuation.yield(.failed(error: ExportError.nothingToExport))
            return
        }

        let now = clock.nowMillis()
        let jobId = UUID().uuidString
        let tmpRoot = files.tmpDir()
        let stagingDir = tmpRoot.appendingPathComponent("export-\(jobId)", isDirectory: true)
        let fm = FileManager.default
        try? fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: stagingDir)
        }

        let isDirectLyrics = request.mode == .lyricsOnly
        let isDirectSingleMidi = request.mode == .midiOnly && plan.takes.count == 1 && plan.takes[0].take.midi != nil
        let isDirectSingleAudio = !isDirectLyrics && request.mode != .midiOnly
            && (request.takeId != nil || (request.mode == .audioTakes && plan.takes.count == 1 && plan.takes[0].midiEntryPath == nil))
            && plan.takes.count == 1

        let outputFileName = plan.summary.outputFileName
        let outputMime = plan.summary.outputMimeType
        let outputURL = tmpRoot.appendingPathComponent(outputFileName, isDirectory: false)
        if fm.fileExists(atPath: outputURL.path) {
            try? fm.removeItem(at: outputURL)
        }

        do {
            if flag.isCancelled || Task.isCancelled {
                throw SongBundleWriterError.aborted
            }

            if isDirectLyrics {
                continuation.yield(.running(progress: 0.2, item: outputFileName))
                let text = planner.standaloneLyricsDocumentText(plan: plan)
                try Data(text.utf8).write(to: outputURL, options: .atomic)
                continuation.yield(.running(progress: 1.0, item: outputFileName))
            } else if isDirectSingleMidi, let midi = plan.takes[0].take.midi {
                continuation.yield(.running(progress: 0.25, item: outputFileName))
                let srcURL = files.fileURL(for: midi.relativePath)
                guard fm.fileExists(atPath: srcURL.path) else {
                    throw DomainException(ExportError.io(detail: "MIDI file missing: \(midi.relativePath)"))
                }
                try fm.copyItem(at: srcURL, to: outputURL)
                continuation.yield(.running(progress: 1.0, item: outputFileName))
            } else if isDirectSingleAudio {
                let single = plan.takes[0]
                let encoder = encoders.encoder(for: request.audioFormat, source: single.source)
                continuation.yield(.running(progress: 0.05, item: outputFileName))
                try encoder.encode(source: single.source, to: outputURL) { fraction in
                    let clamped = min(max(fraction, 0), 1)
                    continuation.yield(.running(progress: clamped, item: outputFileName))
                }
                if flag.isCancelled || Task.isCancelled {
                    throw SongBundleWriterError.aborted
                }
                continuation.yield(.running(progress: 1.0, item: outputFileName))
            } else {
                let entries = try buildEntries(
                    plan: plan,
                    planner: planner,
                    stagingDir: stagingDir,
                    nowMillis: now,
                    flag: flag,
                    onStageProgress: { itemName, fraction in
                        continuation.yield(.running(progress: fraction * 0.5, item: itemName))
                    }
                )
                try bundleWriter.write(entries: entries, to: outputURL) { index, count, path, fraction in
                    if flag.isCancelled || Task.isCancelled {
                        return false
                    }
                    let overall = count == 0 ? 1.0 : (Float(index) + min(max(fraction, 0), 1)) / Float(count)
                    let item = path.split(separator: "/").last.map(String.init)
                    continuation.yield(.running(progress: overall, item: item))
                    return true
                }
            }

            if flag.isCancelled || Task.isCancelled {
                throw SongBundleWriterError.aborted
            }

            let attrs = try fm.attributesOfItem(atPath: outputURL.path)
            let byteSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            continuation.yield(.done(
                fileURL: outputURL,
                fileName: outputURL.lastPathComponent,
                byteSize: byteSize,
                mimeType: outputMime
            ))
        } catch SongBundleWriterError.aborted {
            try? fm.removeItem(at: outputURL)
            continuation.yield(.cancelled)
        } catch is CancellationError {
            try? fm.removeItem(at: outputURL)
            continuation.yield(.cancelled)
        } catch let error as DomainException {
            try? fm.removeItem(at: outputURL)
            continuation.yield(.failed(error: error.error))
        } catch let error as any DomainError {
            try? fm.removeItem(at: outputURL)
            continuation.yield(.failed(error: error))
        } catch {
            try? fm.removeItem(at: outputURL)
            continuation.yield(.failed(error: ExportError.io(detail: error.localizedDescription)))
        }
    }

    private func buildEntries(
        plan: ExportPlanner.Plan,
        planner: ExportPlanner,
        stagingDir: URL,
        nowMillis: Int64,
        flag: CancellationFlag,
        onStageProgress: @Sendable (String, Float) -> Void
    ) throws -> [SongBundleWriter.Entry] {
        var entries: [SongBundleWriter.Entry] = []

        if plan.request.mode == .midiOnly {
            for planned in plan.takes {
                if flag.isCancelled || Task.isCancelled {
                    throw SongBundleWriterError.aborted
                }
                if let midiPath = planned.midiEntryPath, let midi = planned.take.midi {
                    let midiURL = files.fileURL(for: midi.relativePath)
                    entries.append(.file(path: midiPath, fileURL: midiURL, stored: true))
                }
            }
            return entries
        }

        let manifest = planner.manifest(plan: plan, exportedAtMillis: nowMillis, generator: Self.generator)
        let manifestData = try SongBundleManifest.makeEncoder().encode(manifest)
        let manifestString = String(data: manifestData, encoding: .utf8) ?? "{}"
        entries.append(.text(path: "song.json", content: manifestString))

        if plan.includeText {
            entries.append(.text(path: "lyrics.txt", content: planner.lyricsText(plan: plan)))
            entries.append(.text(path: "notes.txt", content: planner.notesText(plan: plan)))
        }

        let totalTakes = max(1, plan.takes.count)
        for (idx, planned) in plan.takes.enumerated() {
            if flag.isCancelled || Task.isCancelled {
                throw SongBundleWriterError.aborted
            }

            let stored = encoders.isStoredInArchive(for: plan.request.audioFormat, source: planned.source)
            if plan.request.audioFormat == .stored && planned.source.mimeType != AudioFormat.mimeRawPcm {
                let srcURL = files.fileURL(for: planned.source.relativePath)
                entries.append(.file(path: planned.audioEntryPath, fileURL: srcURL, stored: stored))
            } else {
                let stagedFileName = planned.audioEntryPath.split(separator: "/").last.map(String.init) ?? "\(planned.take.id).out"
                let stagedURL = stagingDir.appendingPathComponent("\(idx)-\(stagedFileName)", isDirectory: false)
                let encoder = encoders.encoder(for: plan.request.audioFormat, source: planned.source)
                try encoder.encode(source: planned.source, to: stagedURL) { fraction in
                    let overall = (Float(idx) + min(max(fraction, 0), 1)) / Float(totalTakes)
                    onStageProgress(stagedFileName, overall)
                }
                entries.append(.file(path: planned.audioEntryPath, fileURL: stagedURL, stored: stored))
            }

            if let midiPath = planned.midiEntryPath, let midi = planned.take.midi {
                let midiURL = files.fileURL(for: midi.relativePath)
                entries.append(.file(path: midiPath, fileURL: midiURL, stored: true))
            }
        }

        return entries
    }

    private static func jobKey(for request: ExportRequest) -> String {
        "export:\(request.songId)"
    }
}

private final class CancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}
