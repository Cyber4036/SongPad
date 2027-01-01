import Foundation
import Observation
import SongPadModel

@MainActor
@Observable
public final class ExportStore {
    private let songs: any SongRepository
    private let settings: any SettingsRepository
    private let runner: any ExportJobRunner
    private let planner: ExportPlanner

    public private(set) var state: ExportState
    public private(set) var disclosureSeen: Bool
    public private(set) var exportedFileURL: URL?
    public var savedFileConfirmation: String?

    private var lastRequest: ExportRequest?
    private var exportTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var settingsTask: Task<Void, Never>?

    public init(
        songs: any SongRepository,
        resolver: any ExportSourceResolver,
        settings: any SettingsRepository,
        runner: any ExportJobRunner,
        clock: any Clock = SystemClock.shared
    ) {
        self.songs = songs
        self.settings = settings
        self.runner = runner
        self.planner = ExportPlanner(resolver: resolver, clock: clock)
        let initialRequest = ExportRequest(songId: "", mode: .everything, audioFormat: .stored)
        self.state = .selecting(request: initialRequest, summary: nil)
        self.disclosureSeen = settings.isExportDisclosureSeen

        self.settingsTask = Task { [weak self] in
            guard let self else { return }
            for await seen in settings.exportDisclosureSeenStream {
                if Task.isCancelled { break }
                self.disclosureSeen = seen
            }
        }
    }

    public func bind(songId: String, takeId: String? = nil) {
        if case .selecting(let current, _) = state,
           current.songId == songId,
           current.takeId == takeId {
            return
        }
        let initialMode: ExportMode = takeId != nil ? .audioTakes : .everything
        refresh(ExportRequest(songId: songId, mode: initialMode, audioFormat: .stored, takeId: takeId))
    }

    public func setMode(_ mode: ExportMode) {
        guard case .selecting(let request, _) = state else { return }
        let updatedTakeId = (mode == .audioTakes || mode == .midiOnly) ? request.takeId : nil
        var next = request
        next.mode = mode
        next.takeId = updatedTakeId
        refresh(next)
    }

    public func setFormat(_ format: ExportAudioFormat) {
        guard case .selecting(let request, _) = state else { return }
        var next = request
        next.audioFormat = format
        refresh(next)
    }

    public func setBundleFormat(_ bundleFormat: BundleContainerFormat) {
        guard case .selecting(let request, _) = state else { return }
        var next = request
        next.bundleFormat = bundleFormat
        refresh(next)
    }

    public func clearTakeScope() {
        guard case .selecting(let request, _) = state else { return }
        var next = request
        next.takeId = nil
        if next.mode == .midiOnly {
            next.mode = .everything
        }
        refresh(next)
    }

    public func markDisclosureSeen() async {
        disclosureSeen = true
        await settings.markExportDisclosureSeen()
    }

    public func start() {
        guard case .selecting(let request, let summary) = state, let summary else { return }
        if summary.takeCount == 0 && summary.sectionCount == 0 && summary.noteCount == 0 {
            state = .failure(error: .nothingToExport)
            return
        }

        lastRequest = request
        exportedFileURL = nil
        savedFileConfirmation = nil
        state = .preparing(progress: 0, currentItem: nil)

        exportTask?.cancel()
        exportTask = Task { [weak self] in
            guard let self else { return }
            for await status in runner.start(request: request) {
                if Task.isCancelled { break }
                switch status {
                case .queued:
                    self.state = .preparing(progress: 0, currentItem: nil)
                case .running(let progress, let item):
                    self.state = .preparing(progress: progress, currentItem: item)
                case .done(let fileURL, let fileName, let byteSize, let mimeType):
                    self.exportedFileURL = fileURL
                    self.state = .success(bundleName: fileName, byteSize: byteSize, mimeType: mimeType)
                case .failed(let error):
                    if let exportError = error as? ExportError {
                        self.state = .failure(error: exportError)
                    } else {
                        self.state = .failureMessage(error.message)
                    }
                case .cancelled:
                    self.state = .cancelled
                }
            }
        }
    }

    public func cancel() {
        if let lastRequest {
            runner.cancel(request: lastRequest)
        }
        exportTask?.cancel()
        exportTask = nil
        state = .cancelled
    }

    public func reset() {
        let request: ExportRequest?
        if let lastRequest {
            request = lastRequest
        } else if case .selecting(let current, _) = state {
            request = current
        } else {
            request = nil
        }
        guard let request else { return }
        refresh(request)
    }

    public func stop() {
        exportTask?.cancel()
        refreshTask?.cancel()
        settingsTask?.cancel()
    }

    private func refresh(_ request: ExportRequest) {
        let existingSummary: ExportSummary?
        if case .selecting(_, let summary) = state {
            existingSummary = summary
        } else {
            existingSummary = nil
        }
        state = .selecting(request: request, summary: existingSummary)

        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            guard let self else { return }
            guard let detail = await songs.observeSong(songId: request.songId).firstValue() ?? nil else {
                self.state = .failureMessage(DataError.notFound(entity: "Song", id: request.songId).message)
                return
            }
            let plan = await planner.plan(detail: detail, request: request)
            if case .selecting(let currentRequest, _) = self.state, currentRequest == request {
                self.state = .selecting(request: request, summary: plan.summary)
            }
        }
    }
}
