import Foundation

public enum ExportMode: String, Sendable, Codable, CaseIterable, Hashable {
    case everything = "EVERYTHING"
    case audioTakes = "AUDIO_TAKES"
    case lyricsOnly = "LYRICS_ONLY"
    case midiOnly = "MIDI_ONLY"
}

public enum BundleContainerFormat: String, Sendable, Codable, CaseIterable, Hashable {
    case songpad = "SONGPAD"
    case zip = "ZIP"

    public var fileExtension: String {
        switch self {
        case .songpad: return "songpad"
        case .zip: return "zip"
        }
    }

    public var mimeType: String {
        switch self {
        case .songpad: return AudioFormat.mimeSongpadProject
        case .zip: return "application/zip"
        }
    }
}

public enum ExportAudioFormat: String, Sendable, Codable, CaseIterable, Hashable {
    case stored = "STORED"
    case wav = "WAV"
    case mp3 = "MP3"

    public var fileExtension: String {
        switch self {
        case .stored: return ""
        case .wav: return "wav"
        case .mp3: return "mp3"
        }
    }

    public var mime: String {
        switch self {
        case .stored: return ""
        case .wav: return AudioFormat.mimeWav
        case .mp3: return AudioFormat.mimeMp3
        }
    }

    /// Normative label for the export confirmation screen.
    public func label(sourceIsLossless: Bool) -> String {
        switch self {
        case .stored:
            return sourceIsLossless ? "Lossless (FLAC)" : "Compressed — small files (M4A)"
        case .wav:
            return sourceIsLossless
                ? "Uncompressed — for DAWs (bit-exact from lossless)"
                : "Uncompressed — for DAWs (decoded from compressed source)"
        case .mp3:
            return "MP3 — universal compatibility"
        }
    }
}

public struct ExportSource: Sendable, Equatable, Hashable {
    public let takeId: String
    public let relativePath: String
    public let mimeType: String
    public let isLossless: Bool
    public let durationMs: Int64
    public let byteSize: Int64

    public init(
        takeId: String,
        relativePath: String,
        mimeType: String,
        isLossless: Bool,
        durationMs: Int64,
        byteSize: Int64
    ) {
        self.takeId = takeId
        self.relativePath = relativePath
        self.mimeType = mimeType
        self.isLossless = isLossless
        self.durationMs = durationMs
        self.byteSize = byteSize
    }
}

/// Export encoder contract implemented in `SongPadAudio` (WAV, StoredCopy, LAME MP3).
public protocol AudioExportEncoder: Sendable {
    var fileExtension: String { get }
    var mimeType: String { get }
    var isAvailable: Bool { get }
    func encode(source: ExportSource, to destinationURL: URL, onProgress: @Sendable (Float) -> Void) throws
}

public struct ExportRequest: Sendable, Equatable, Hashable {
    public var songId: String
    public var mode: ExportMode
    public var audioFormat: ExportAudioFormat
    public var takeId: String?
    public var bundleFormat: BundleContainerFormat

    public init(
        songId: String,
        mode: ExportMode,
        audioFormat: ExportAudioFormat,
        takeId: String? = nil,
        bundleFormat: BundleContainerFormat = .songpad
    ) {
        self.songId = songId
        self.mode = mode
        self.audioFormat = audioFormat
        self.takeId = takeId
        self.bundleFormat = bundleFormat
    }
}

public enum ExportState: Sendable, Equatable {
    case selecting(request: ExportRequest, summary: ExportSummary?)
    case preparing(progress: Float, currentItem: String?)
    case success(bundleName: String, byteSize: Int64, mimeType: String)
    case failure(error: ExportError)
    case failureMessage(String)
    case cancelled
}

public struct ExportSummary: Sendable, Equatable, Hashable {
    public let songName: String
    public let takeCount: Int
    public let midiCount: Int
    public let sectionCount: Int
    public let noteCount: Int
    public let losslessTakeCount: Int
    public let estimatedBytes: Int64
    public let outputFileName: String
    public let outputMimeType: String
    public let selectedTakeName: String?
    public let selectedTakeHasMidi: Bool

    public init(
        songName: String,
        takeCount: Int,
        midiCount: Int,
        sectionCount: Int,
        noteCount: Int,
        losslessTakeCount: Int,
        estimatedBytes: Int64,
        outputFileName: String = "",
        outputMimeType: String = "application/zip",
        selectedTakeName: String? = nil,
        selectedTakeHasMidi: Bool = false
    ) {
        self.songName = songName
        self.takeCount = takeCount
        self.midiCount = midiCount
        self.sectionCount = sectionCount
        self.noteCount = noteCount
        self.losslessTakeCount = losslessTakeCount
        self.estimatedBytes = estimatedBytes
        self.outputFileName = outputFileName
        self.outputMimeType = outputMimeType
        self.selectedTakeName = selectedTakeName
        self.selectedTakeHasMidi = selectedTakeHasMidi
    }

    public var hasLossyTakes: Bool { takeCount > losslessTakeCount }
}

public enum ImportFileKind: String, Sendable, Codable, CaseIterable, Hashable {
    case songBundle = "SONG_BUNDLE"
    case audio = "AUDIO"
    case midi = "MIDI"
    case lyrics = "LYRICS"
}

public enum ImportDestination: Sendable, Equatable, Hashable {
    case unfiled
    case existingSong(songId: String)
    case newSong(name: String)
}

public struct StagedImportItem: Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public let stagedPath: String
    public let displayName: String
    public let mimeType: String?
    public let kind: ImportFileKind
    public let byteSize: Int64
    public let contentHash: String
    public let durationMs: Int64
    public let suggestedTitle: String
    public let bundleSongName: String?
    public let bundleTakeCount: Int
    public let bundleSectionCount: Int
    public let bundleNoteCount: Int
    public let midiNoteCount: Int
    public let lyricsPreviewSnippet: String?
    public let duplicateWarning: String?

    public init(
        id: String,
        stagedPath: String,
        displayName: String,
        mimeType: String?,
        kind: ImportFileKind,
        byteSize: Int64,
        contentHash: String,
        durationMs: Int64 = 0,
        suggestedTitle: String? = nil,
        bundleSongName: String? = nil,
        bundleTakeCount: Int = 0,
        bundleSectionCount: Int = 0,
        bundleNoteCount: Int = 0,
        midiNoteCount: Int = 0,
        lyricsPreviewSnippet: String? = nil,
        duplicateWarning: String? = nil
    ) {
        self.id = id
        self.stagedPath = stagedPath
        self.displayName = displayName
        self.mimeType = mimeType
        self.kind = kind
        self.byteSize = byteSize
        self.contentHash = contentHash
        self.durationMs = durationMs
        if let suggestedTitle {
            self.suggestedTitle = suggestedTitle
        } else if let dotIndex = displayName.lastIndex(of: "."), dotIndex > displayName.startIndex {
            self.suggestedTitle = String(displayName[..<dotIndex])
        } else {
            self.suggestedTitle = displayName
        }
        self.bundleSongName = bundleSongName
        self.bundleTakeCount = bundleTakeCount
        self.bundleSectionCount = bundleSectionCount
        self.bundleNoteCount = bundleNoteCount
        self.midiNoteCount = midiNoteCount
        self.lyricsPreviewSnippet = lyricsPreviewSnippet
        self.duplicateWarning = duplicateWarning
    }
}

public enum ImportResult: Sendable, Equatable, Hashable {
    case songBundleImported(
        songId: String,
        songName: String,
        takeCount: Int,
        sectionCount: Int,
        noteCount: Int
    )
    case takeImported(
        takeId: String,
        takeName: String,
        songId: String?,
        durationMs: Int64,
        isMidi: Bool
    )
    case lyricsImported(
        documentId: String,
        documentName: String,
        songId: String?,
        sectionCount: Int
    )
}

/// Unified 2-stage round-trip importer for `.songpad`/`.zip`, audio, MIDI (`.mid`), and lyrics (`.txt`).
public protocol SongPadImporter: Sendable {
    func importFromURL(
        _ url: URL,
        displayName: String?,
        mimeType: String?,
        targetSongId: String?
    ) async -> Result<ImportResult, DomainException>

    func importFromData(
        _ data: Data,
        displayName: String,
        mimeType: String?,
        targetSongId: String?
    ) async -> Result<ImportResult, DomainException>

    func stageImportURL(
        _ url: URL,
        displayName: String?,
        mimeType: String?
    ) async -> Result<StagedImportItem, DomainException>

    func stageImportData(
        _ data: Data,
        displayName: String,
        mimeType: String?
    ) async -> Result<StagedImportItem, DomainException>

    func commitStagedImport(
        _ item: StagedImportItem,
        destination: ImportDestination
    ) async -> Result<ImportResult, DomainException>

    func discardStagedImport(_ item: StagedImportItem)
}
