import Foundation
import Observation
import SongPadModel

public enum DestinationMode: String, Sendable, CaseIterable, Equatable, Hashable {
    case unfiled = "UNFILED"
    case newSong = "NEW_SONG"
    case existingSong = "EXISTING_SONG"
}

public struct ImportFlowUiState: Sendable, Equatable {
    public var isStaging: Bool
    public var isImporting: Bool
    public var stagedItems: [StagedImportItem]
    public var stageErrors: [String]
    public var destinationMode: DestinationMode
    public var newSongName: String
    public var selectedSongId: String?
    public var completionTitle: String?
    public var completionBody: String?
    public var completedSongId: String?
    public var isError: Bool

    public init(
        isStaging: Bool = false,
        isImporting: Bool = false,
        stagedItems: [StagedImportItem] = [],
        stageErrors: [String] = [],
        destinationMode: DestinationMode = .unfiled,
        newSongName: String = "",
        selectedSongId: String? = nil,
        completionTitle: String? = nil,
        completionBody: String? = nil,
        completedSongId: String? = nil,
        isError: Bool = false
    ) {
        self.isStaging = isStaging
        self.isImporting = isImporting
        self.stagedItems = stagedItems
        self.stageErrors = stageErrors
        self.destinationMode = destinationMode
        self.newSongName = newSongName
        self.selectedSongId = selectedSongId
        self.completionTitle = completionTitle
        self.completionBody = completionBody
        self.completedSongId = completedSongId
        self.isError = isError
    }

    public var isOpen: Bool {
        isStaging || isImporting || !stagedItems.isEmpty || !stageErrors.isEmpty || completionTitle != nil
    }

    public var hasNonBundleItems: Bool {
        stagedItems.contains { $0.kind != .songBundle }
    }

    public func toDestination() -> ImportDestination {
        switch destinationMode {
        case .unfiled:
            return .unfiled
        case .newSong:
            return .newSong(name: newSongName.trimmingCharacters(in: .whitespacesAndNewlines))
        case .existingSong:
            if let selectedSongId {
                return .existingSong(songId: selectedSongId)
            }
            return .unfiled
        }
    }
}

@MainActor
@Observable
public final class ImportStore {
    private let importer: any SongPadImporter
    private let songs: any SongRepository

    public var state: ImportFlowUiState = ImportFlowUiState()
    public private(set) var availableSongs: [Song] = []

    private var songsTask: Task<Void, Never>?

    public init(
        importer: any SongPadImporter,
        songs: any SongRepository,
        autoObserveSongs: Bool = true
    ) {
        self.importer = importer
        self.songs = songs
        if autoObserveSongs {
            startObservingSongs()
        }
    }

    public func startObservingSongs() {
        guard songsTask == nil else { return }
        songsTask = Task { [weak self] in
            guard let self else { return }
            for await list in songs.observeSongs(filter: .all) {
                if Task.isCancelled { break }
                self.availableSongs = list
            }
        }
    }

    public func stop() {
        songsTask?.cancel()
        songsTask = nil
    }

    public func stageURLs(
        _ urls: [URL],
        preselectedSongId: String? = nil
    ) async {
        guard !urls.isEmpty else { return }
        state = ImportFlowUiState(
            isStaging: true,
            destinationMode: preselectedSongId != nil ? .existingSong : .unfiled,
            selectedSongId: preselectedSongId
        )

        var staged: [StagedImportItem] = []
        var errors: [String] = []

        for url in urls {
            let name = url.lastPathComponent
            switch await importer.stageImportURL(url, displayName: name, mimeType: nil) {
            case .success(let item):
                staged.append(item)
            case .failure(let err):
                errors.append("\(name): \(err.error.message)")
            }
        }

        finishStaging(staged: staged, errors: errors, preselectedSongId: preselectedSongId)
    }

    public func stageDataItems(
        _ items: [(data: Data, displayName: String, mimeType: String?)],
        preselectedSongId: String? = nil
    ) async {
        guard !items.isEmpty else { return }
        state = ImportFlowUiState(
            isStaging: true,
            destinationMode: preselectedSongId != nil ? .existingSong : .unfiled,
            selectedSongId: preselectedSongId
        )

        var staged: [StagedImportItem] = []
        var errors: [String] = []

        for entry in items {
            switch await importer.stageImportData(entry.data, displayName: entry.displayName, mimeType: entry.mimeType) {
            case .success(let item):
                staged.append(item)
            case .failure(let err):
                errors.append("\(entry.displayName): \(err.error.message)")
            }
        }

        finishStaging(staged: staged, errors: errors, preselectedSongId: preselectedSongId)
    }

    public func removeStagedItem(_ itemId: String) {
        if let target = state.stagedItems.first(where: { $0.id == itemId }) {
            importer.discardStagedImport(target)
        }
        state.stagedItems.removeAll { $0.id == itemId }
    }

    public func setDestinationMode(_ mode: DestinationMode) {
        state.destinationMode = mode
        if mode == .existingSong && state.selectedSongId == nil {
            state.selectedSongId = availableSongs.first?.id
        }
    }

    public func setNewSongName(_ name: String) {
        state.newSongName = name
    }

    public func setSelectedSongId(_ songId: String) {
        state.selectedSongId = songId
        state.destinationMode = .existingSong
    }

    public func commitStagedImports() async {
        guard !state.isImporting, !state.stagedItems.isEmpty else { return }
        state.isImporting = true

        var results: [ImportResult] = []
        var failures: [String] = []
        var batchCreatedSongId: String?
        let requestedDest = state.toDestination()
        let itemsToCommit = state.stagedItems

        for item in itemsToCommit {
            let effectiveDest: ImportDestination
            if item.kind != .songBundle, case .newSong = requestedDest, let batchId = batchCreatedSongId {
                effectiveDest = .existingSong(songId: batchId)
            } else {
                effectiveDest = requestedDest
            }

            switch await importer.commitStagedImport(item, destination: effectiveDest) {
            case .success(let result):
                results.append(result)
                if batchCreatedSongId == nil, case .newSong = requestedDest {
                    batchCreatedSongId = Self.songId(from: result)
                }
            case .failure(let err):
                failures.append("\(item.displayName): \(err.error.message)")
            }
        }

        let completedSongId = results.compactMap(Self.songId(from:)).first
        let summary = Self.summarizeBatchResults(results: results, failures: failures)
        state = ImportFlowUiState(
            completionTitle: summary.title,
            completionBody: summary.body,
            completedSongId: completedSongId,
            isError: summary.isError
        )
    }

    public func dismiss() {
        for item in state.stagedItems {
            importer.discardStagedImport(item)
        }
        state = ImportFlowUiState()
    }

    // MARK: - Helpers

    private func finishStaging(
        staged: [StagedImportItem],
        errors: [String],
        preselectedSongId: String?
    ) {
        let firstSuggested = staged.first { $0.kind != .songBundle }?.suggestedTitle ?? ""
        let initialMode: DestinationMode = preselectedSongId != nil ? .existingSong : .unfiled
        let defaultSongId = preselectedSongId ?? availableSongs.first?.id
        let failedAll = staged.isEmpty && !errors.isEmpty

        state = ImportFlowUiState(
            isStaging: false,
            isImporting: false,
            stagedItems: staged,
            stageErrors: errors,
            destinationMode: initialMode,
            newSongName: firstSuggested,
            selectedSongId: defaultSongId,
            completionTitle: failedAll ? "Could not import files" : nil,
            completionBody: failedAll ? errors.joined(separator: "\n") : nil,
            completedSongId: nil,
            isError: failedAll
        )
    }

    private static func songId(from result: ImportResult) -> String? {
        switch result {
        case .songBundleImported(let songId, _, _, _, _): return songId
        case .takeImported(_, _, let songId, _, _): return songId
        case .lyricsImported(_, _, let songId, _): return songId
        }
    }

    private static func summarizeBatchResults(
        results: [ImportResult],
        failures: [String]
    ) -> (title: String, body: String, isError: Bool) {
        if results.isEmpty {
            let detail = failures.joined(separator: "\n")
            return ("Import failed", detail.isEmpty ? "No files were imported." : detail, true)
        }

        if results.count == 1 && failures.isEmpty {
            switch results[0] {
            case .songBundleImported(_, let songName, let takeCount, let sectionCount, let noteCount):
                var parts: [String] = []
                if takeCount > 0 { parts.append("\(takeCount) take\(takeCount == 1 ? "" : "s")") }
                if sectionCount > 0 { parts.append("\(sectionCount) lyric section\(sectionCount == 1 ? "" : "s")") }
                if noteCount > 0 { parts.append("\(noteCount) note\(noteCount == 1 ? "" : "s")") }
                let body = parts.isEmpty ? "Song restored to your library." : parts.joined(separator: " · ")
                return ("Imported \"\(songName)\"", body, false)

            case .takeImported(_, let takeName, let songId, _, let isMidi):
                let title = isMidi ? "Imported MIDI take \"\(takeName)\"" : "Imported take \"\(takeName)\""
                let body = songId != nil ? "Added to song." : "Saved as an unfiled take in your Library."
                return (title, body, false)

            case .lyricsImported(_, let documentName, _, let sectionCount):
                let body = "\(sectionCount) section\(sectionCount == 1 ? "" : "s") ready to edit."
                return ("Imported lyrics \"\(documentName)\"", body, false)
            }
        }

        let songsCount = results.filter { if case .songBundleImported = $0 { return true }; return false }.count
        let takesCount = results.filter { if case .takeImported = $0 { return true }; return false }.count
        let lyricsCount = results.filter { if case .lyricsImported = $0 { return true }; return false }.count

        var parts: [String] = []
        if songsCount > 0 { parts.append("\(songsCount) song project\(songsCount == 1 ? "" : "s")") }
        if takesCount > 0 { parts.append("\(takesCount) take\(takesCount == 1 ? "" : "s")") }
        if lyricsCount > 0 { parts.append("\(lyricsCount) lyrics file\(lyricsCount == 1 ? "" : "s")") }

        var body = "Imported \(parts.joined(separator: ", "))."
        if !failures.isEmpty {
            body += "\nSkipped \(failures.count): \(failures[0])"
        }
        return ("Imported \(results.count) files", body, false)
    }
}
