import CryptoKit
import Foundation
import SongPadAudio
import SongPadMIDI
import SongPadModel
import ZIPFoundation

#if canImport(AudioToolbox)
import AudioToolbox
#endif

/// Unified 2-stage round-trip importer supporting:
/// 1. `.songpad` / `.zip` project bundles (`song.json`, `lyrics.txt`, `notes.txt`, `audio/`, `midi/`)
/// 2. Standalone audio files (`.m4a`, `.flac`, `.wav`, `.mp3`, `.aac`, `.pcm`) with `peaks.wave` generation
///    and graceful `DataError.io("Unsupported audio codec...")` rejection for `.ogg` / unsupported codecs
/// 3. Standalone `.mid` files generating a silent 8 kHz 16-bit mono `audio.wav` + synthetic `peaks.wave`
/// 4. Plain-text lyrics (`.txt`) parsed into structured `Section`s
public final class SongPadImporterImpl: SongPadImporter, @unchecked Sendable {
    public struct ParsedSection: Sendable, Equatable, Hashable {
        public let label: String
        public let tag: SectionTag
        public let customLabel: String?
        public let bodyText: String

        public init(label: String, tag: SectionTag, customLabel: String?, bodyText: String) {
            self.label = label
            self.tag = tag
            self.customLabel = customLabel
            self.bodyText = bodyText
        }
    }

    private static let audioExtensions: Set<String> = ["m4a", "flac", "wav", "mp3", "aac", "ogg", "oga", "opus", "wma", "pcm"]
    private static let midiExtensions: Set<String> = ["mid", "midi"]
    private static let unsupportedAudioExtensions: Set<String> = ["ogg", "oga", "opus", "wma"]

    private let songs: any SongRepository
    private let takes: any TakeRepository
    private let lyrics: any LyricsRepository
    private let notes: any NoteRepository
    private let files: any TakeFileStore
    private let pcmDecoder: PcmDecoder
    private let ids: any IdGenerator

    private let hashLock = NSLock()
    private var committedContentHashes: [String: String] = [:]

    public init(
        songs: any SongRepository,
        takes: any TakeRepository,
        lyrics: any LyricsRepository,
        notes: any NoteRepository,
        files: any TakeFileStore,
        pcmDecoder: PcmDecoder,
        ids: any IdGenerator = UuidV7.shared
    ) {
        self.songs = songs
        self.takes = takes
        self.lyrics = lyrics
        self.notes = notes
        self.files = files
        self.pcmDecoder = pcmDecoder
        self.ids = ids
    }

    // MARK: - SongPadImporter Protocol

    public func importFromURL(
        _ url: URL,
        displayName: String?,
        mimeType: String?,
        targetSongId: String?
    ) async -> Result<ImportResult, DomainException> {
        switch await stageImportURL(url, displayName: displayName, mimeType: mimeType) {
        case .failure(let error):
            return .failure(error)
        case .success(let staged):
            let dest: ImportDestination = targetSongId.map { .existingSong(songId: $0) } ?? .unfiled
            return await commitStagedImport(staged, destination: dest)
        }
    }

    public func importFromData(
        _ data: Data,
        displayName: String,
        mimeType: String?,
        targetSongId: String?
    ) async -> Result<ImportResult, DomainException> {
        switch await stageImportData(data, displayName: displayName, mimeType: mimeType) {
        case .failure(let error):
            return .failure(error)
        case .success(let staged):
            let dest: ImportDestination = targetSongId.map { .existingSong(songId: $0) } ?? .unfiled
            return await commitStagedImport(staged, destination: dest)
        }
    }

    public func stageImportURL(
        _ url: URL,
        displayName: String?,
        mimeType: String?
    ) async -> Result<StagedImportItem, DomainException> {
        let resolvedName = (displayName?.isEmpty == false ? displayName! : url.lastPathComponent)
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        return await stageImportStream(displayName: resolvedName, mimeType: mimeType) {
            InputStream(url: url)
        }
    }

    public func stageImportData(
        _ data: Data,
        displayName: String,
        mimeType: String?
    ) async -> Result<StagedImportItem, DomainException> {
        await stageImportStream(displayName: displayName, mimeType: mimeType) {
            InputStream(data: data)
        }
    }

    public func stageImportStream(
        displayName: String,
        mimeType: String?,
        openStream: @Sendable () -> InputStream?
    ) async -> Result<StagedImportItem, DomainException> {
        let stageId = ids.newId()
        let tmpDir = files.tmpDir()
        let rawTempURL = tmpDir.appendingPathComponent("import-stage-\(stageId).tmp", isDirectory: false)
        let fm = FileManager.default

        do {
            guard let stream = openStream() else {
                return domainFailure(DataError.io(detail: "Could not open selected file."))
            }

            let copyResult = try Self.streamToTempFileAndHash(stream: stream, destinationURL: rawTempURL)
            if copyResult.byteSize == 0 {
                try? fm.removeItem(at: rawTempURL)
                return domainFailure(DataError.invalidInput(reason: "The selected file is empty."))
            }

            let magic = Self.readMagicBytes(url: rawTempURL, count: 12)
            let cleanName = Self.cleanFileName(displayName)
            let ext = (cleanName as NSString).pathExtension.lowercased()

            if Self.isZipMagic(magic) {
                return try await stageZipArchive(
                    stageId: stageId,
                    rawTempURL: rawTempURL,
                    cleanName: cleanName,
                    mimeType: mimeType,
                    contentHash: copyResult.sha256Hex
                )
            } else if Self.isMidiMagicOrExtension(magic: magic, ext: ext, mimeType: mimeType) {
                return try await stageMidiFile(
                    stageId: stageId,
                    rawTempURL: rawTempURL,
                    cleanName: cleanName,
                    mimeType: mimeType,
                    contentHash: copyResult.sha256Hex
                )
            } else if Self.isAudioMagicOrExtension(magic: magic, ext: ext, mimeType: mimeType) {
                return try await stageAudioFile(
                    stageId: stageId,
                    rawTempURL: rawTempURL,
                    cleanName: cleanName,
                    ext: ext,
                    mimeType: mimeType,
                    magic: magic,
                    contentHash: copyResult.sha256Hex
                )
            } else {
                return try await stageLyricsFile(
                    stageId: stageId,
                    rawTempURL: rawTempURL,
                    cleanName: cleanName,
                    mimeType: mimeType,
                    contentHash: copyResult.sha256Hex
                )
            }
        } catch let error as DomainException {
            try? fm.removeItem(at: rawTempURL)
            return .failure(error)
        } catch {
            try? fm.removeItem(at: rawTempURL)
            return domainFailure(DataError.io(detail: error.localizedDescription))
        }
    }

    public func commitStagedImport(
        _ item: StagedImportItem,
        destination: ImportDestination
    ) async -> Result<ImportResult, DomainException> {
        let fm = FileManager.default
        let stagedURL = URL(fileURLWithPath: item.stagedPath)
        guard fm.fileExists(atPath: stagedURL.path),
              let attrs = try? fm.attributesOfItem(atPath: stagedURL.path),
              let size = (attrs[.size] as? NSNumber)?.int64Value,
              size > 0 else {
            return domainFailure(DataError.io(detail: "Staged import file is no longer available."))
        }

        defer {
            try? fm.removeItem(at: stagedURL)
        }

        do {
            let targetSongId: String?
            switch destination {
            case .unfiled:
                targetSongId = nil
            case .existingSong(let songId):
                targetSongId = songId
            case .newSong(let requestedName):
                if item.kind == .songBundle {
                    targetSongId = nil
                } else {
                    let trimmed = requestedName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let fallback = item.suggestedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    let baseName = !trimmed.isEmpty ? trimmed : (!fallback.isEmpty ? fallback : "Imported Song")
                    let uniqueName = await uniqueSongName(baseName)
                    let created = try await songs.create(name: uniqueName, adoptTakeId: nil).get()
                    targetSongId = created.id
                }
            }

            let cleanName = Self.cleanFileName(item.displayName)
            let ext = (cleanName as NSString).pathExtension.lowercased()
            let magic = Self.readMagicBytes(url: stagedURL, count: 12)

            let result: ImportResult
            switch item.kind {
            case .songBundle:
                result = try await importZipArchive(
                    zipURL: stagedURL,
                    displayName: cleanName,
                    targetSongId: targetSongId
                )
            case .midi:
                result = try await importStandaloneMidi(
                    tempURL: stagedURL,
                    displayName: cleanName,
                    targetSongId: targetSongId
                )
            case .audio:
                result = try await importStandaloneAudio(
                    tempURL: stagedURL,
                    displayName: cleanName,
                    ext: ext,
                    mimeType: item.mimeType,
                    magic: magic,
                    targetSongId: targetSongId
                )
            case .lyrics:
                result = try await importStandaloneLyrics(
                    tempURL: stagedURL,
                    displayName: cleanName,
                    targetSongId: targetSongId
                )
            }

            recordCommittedHash(item.contentHash, label: item.bundleSongName ?? item.suggestedTitle)
            return .success(result)
        } catch let error as DomainException {
            return .failure(error)
        } catch {
            return domainFailure(DataError.io(detail: error.localizedDescription))
        }
    }

    public func discardStagedImport(_ item: StagedImportItem) {
        try? FileManager.default.removeItem(atPath: item.stagedPath)
    }

    // MARK: - Stage Helpers

    private func stageZipArchive(
        stageId: String,
        rawTempURL: URL,
        cleanName: String,
        mimeType: String?,
        contentHash: String
    ) async throws -> Result<StagedImportItem, DomainException> {
        let stagedZipURL = files.tmpDir().appendingPathComponent("import-stage-\(stageId).zip", isDirectory: false)
        try Self.moveReplacing(from: rawTempURL, to: stagedZipURL)

        do {
            let inspection = try Self.inspectZipArchive(at: stagedZipURL)
            if let manifest = inspection.manifest {
                let fallback = Self.stripArchiveExtension(cleanName)
                let songTitle = manifest.song.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? (fallback.isEmpty ? "Imported Song" : fallback)
                    : manifest.song.name
                let dupWarning = await detectBundleDuplicateWarning(songTitle: songTitle, contentHash: contentHash)
                let attrs = try FileManager.default.attributesOfItem(atPath: stagedZipURL.path)
                let byteSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
                return .success(
                    StagedImportItem(
                        id: stageId,
                        stagedPath: stagedZipURL.path,
                        displayName: cleanName,
                        mimeType: mimeType ?? AudioFormat.mimeSongpadProject,
                        kind: .songBundle,
                        byteSize: byteSize,
                        contentHash: contentHash,
                        suggestedTitle: songTitle,
                        bundleSongName: songTitle,
                        bundleTakeCount: manifest.takes.count,
                        bundleSectionCount: manifest.sections.count,
                        bundleNoteCount: manifest.notes.count,
                        duplicateWarning: dupWarning
                    )
                )
            }

            if inspection.genericAudioOrMidiCount == 0 && inspection.genericLyricsCount == 0 {
                try? FileManager.default.removeItem(at: stagedZipURL)
                return domainFailure(DataError.invalidInput(reason: "No recognizable audio, MIDI, or lyrics found in this archive."))
            }

            let stripped = Self.stripArchiveExtension(cleanName)
            let songTitle = stripped.isEmpty ? "Imported Song" : stripped
            let dupWarning = await detectBundleDuplicateWarning(songTitle: songTitle, contentHash: contentHash)
            let attrs = try FileManager.default.attributesOfItem(atPath: stagedZipURL.path)
            let byteSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0

            return .success(
                StagedImportItem(
                    id: stageId,
                    stagedPath: stagedZipURL.path,
                    displayName: cleanName,
                    mimeType: mimeType ?? "application/zip",
                    kind: .songBundle,
                    byteSize: byteSize,
                    contentHash: contentHash,
                    suggestedTitle: songTitle,
                    bundleSongName: songTitle,
                    bundleTakeCount: inspection.genericAudioOrMidiCount,
                    bundleSectionCount: inspection.genericLyricsCount,
                    duplicateWarning: dupWarning
                )
            )
        } catch {
            try? FileManager.default.removeItem(at: stagedZipURL)
            return domainFailure(DataError.io(detail: error.localizedDescription))
        }
    }

    private func stageAudioFile(
        stageId: String,
        rawTempURL: URL,
        cleanName: String,
        ext: String,
        mimeType: String?,
        magic: [UInt8],
        contentHash: String
    ) async throws -> Result<StagedImportItem, DomainException> {
        let resolvedExt = Self.resolveAudioExtension(ext: ext, mimeType: mimeType, magic: magic)
        if Self.isUnsupportedAudioCodec(ext: resolvedExt, mimeType: mimeType, magic: magic) {
            try? FileManager.default.removeItem(at: rawTempURL)
            return domainFailure(
                DataError.io(detail: "Unsupported audio codec: .\(resolvedExt) is not supported on iOS")
            )
        }

        let stagedAudioURL = files.tmpDir().appendingPathComponent("import-stage-\(stageId).\(resolvedExt)", isDirectory: false)
        try Self.moveReplacing(from: rawTempURL, to: stagedAudioURL)

        let (_, storedMime) = Self.storedPathAndMime(takeId: stageId, ext: resolvedExt)
        let attrs = try FileManager.default.attributesOfItem(atPath: stagedAudioURL.path)
        let byteSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let durationMs = max(Int64(1_000), Self.probeDurationMs(fileURL: stagedAudioURL, mimeType: storedMime, byteSize: byteSize))

        let rawTitle = ((cleanName as NSString).deletingPathExtension)
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let baseTitle = rawTitle.isEmpty ? "Imported Audio" : rawTitle
        let duplicateWarning = await detectDuplicateTakeWarning(
            takeName: baseTitle,
            byteSize: byteSize,
            durationMs: durationMs,
            contentHash: contentHash,
            isMidi: false
        )

        return .success(
            StagedImportItem(
                id: stageId,
                stagedPath: stagedAudioURL.path,
                displayName: cleanName,
                mimeType: storedMime,
                kind: .audio,
                byteSize: byteSize,
                contentHash: contentHash,
                durationMs: durationMs,
                suggestedTitle: baseTitle,
                duplicateWarning: duplicateWarning
            )
        )
    }

    private func stageMidiFile(
        stageId: String,
        rawTempURL: URL,
        cleanName: String,
        mimeType: String?,
        contentHash: String
    ) async throws -> Result<StagedImportItem, DomainException> {
        let stagedMidiURL = files.tmpDir().appendingPathComponent("import-stage-\(stageId).mid", isDirectory: false)
        try Self.moveReplacing(from: rawTempURL, to: stagedMidiURL)

        let data = try Data(contentsOf: stagedMidiURL)
        let events = PianoNoteAnalyzer.readSmfBytes(data)
        let timeline = PianoNoteAnalyzer.analyzeEvents(events)
        let maxEndMs = timeline.notes.map(\.endMs).max() ?? 4_000
        let durationMs = min(max(maxEndMs, 1_000), 600_000)

        let rawTitle = ((cleanName as NSString).deletingPathExtension)
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let baseTitle = rawTitle.isEmpty ? "Imported MIDI" : rawTitle
        let byteSize = Int64(data.count)
        let duplicateWarning = await detectDuplicateTakeWarning(
            takeName: baseTitle,
            byteSize: byteSize,
            durationMs: durationMs,
            contentHash: contentHash,
            isMidi: true
        )

        return .success(
            StagedImportItem(
                id: stageId,
                stagedPath: stagedMidiURL.path,
                displayName: cleanName,
                mimeType: mimeType ?? AudioFormat.mimeMidi,
                kind: .midi,
                byteSize: byteSize,
                contentHash: contentHash,
                durationMs: durationMs,
                suggestedTitle: baseTitle,
                midiNoteCount: timeline.notes.count,
                duplicateWarning: duplicateWarning
            )
        )
    }

    private func stageLyricsFile(
        stageId: String,
        rawTempURL: URL,
        cleanName: String,
        mimeType: String?,
        contentHash: String
    ) async throws -> Result<StagedImportItem, DomainException> {
        let data = try Data(contentsOf: rawTempURL)
        let sampleLen = min(data.count, 2048)
        var nonTextCount = 0
        for i in 0..<sampleLen {
            let b = data[i]
            if b == 0 || b < 0x09 || (b >= 0x0E && b <= 0x1F) {
                nonTextCount += 1
            }
        }
        if sampleLen > 0 && nonTextCount * 5 > sampleLen {
            try? FileManager.default.removeItem(at: rawTempURL)
            return domainFailure(
                DataError.invalidInput(reason: "Unsupported file format. SongPad imports .songpad/.zip bundles, audio, MIDI, and text lyrics.")
            )
        }

        guard let text = String(data: data, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            try? FileManager.default.removeItem(at: rawTempURL)
            return domainFailure(DataError.invalidInput(reason: "The text file is empty."))
        }

        let stagedTxtURL = files.tmpDir().appendingPathComponent("import-stage-\(stageId).txt", isDirectory: false)
        try Self.moveReplacing(from: rawTempURL, to: stagedTxtURL)

        let mainText = Self.splitBeforeNotesMarker(text).main
        let parsed = Self.parsePlainTextLyrics(mainText)
        let snippet = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(2)
            .joined(separator: " · ")
        let clippedSnippet = String(snippet.prefix(120))

        var baseTitle = (cleanName as NSString).deletingPathExtension
        if baseTitle.hasSuffix("_Lyrics") {
            baseTitle = String(baseTitle.dropLast("_Lyrics".count))
        }
        baseTitle = baseTitle.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if baseTitle.isEmpty { baseTitle = "Imported Lyrics" }

        let duplicateWarning = lookupCommittedHash(contentHash).map {
            "Exact duplicate (SHA-256 match) of \"\($0)\" was already imported."
        }

        return .success(
            StagedImportItem(
                id: stageId,
                stagedPath: stagedTxtURL.path,
                displayName: cleanName,
                mimeType: mimeType ?? "text/plain",
                kind: .lyrics,
                byteSize: Int64(data.count),
                contentHash: contentHash,
                suggestedTitle: baseTitle,
                bundleSectionCount: max(1, parsed.count),
                lyricsPreviewSnippet: clippedSnippet,
                duplicateWarning: duplicateWarning
            )
        )
    }

    // MARK: - Duplicate Detection (SHA-256 + Metadata)

    private func detectBundleDuplicateWarning(songTitle: String, contentHash: String) async -> String? {
        if let existingLabel = lookupCommittedHash(contentHash) {
            return "Exact duplicate (SHA-256 match) of \"\(existingLabel)\" — importing will create a separate copy."
        }
        if await songs.nameExists(songTitle) {
            return "A song named \"\(songTitle)\" already exists — importing will create a separate copy."
        }
        return nil
    }

    private func detectDuplicateTakeWarning(
        takeName: String,
        byteSize: Int64,
        durationMs: Int64,
        contentHash: String,
        isMidi: Bool = false
    ) async -> String? {
        if let existingLabel = lookupCommittedHash(contentHash) {
            return "Exact duplicate (SHA-256 match) of \"\(existingLabel)\" is already in your Library."
        }

        let unassigned = (await takes.observeUnassigned().firstValue()) ?? []
        if let match = findMatchingTake(
            in: unassigned,
            takeName: takeName,
            byteSize: byteSize,
            durationMs: durationMs,
            contentHash: contentHash,
            isMidi: isMidi
        ) {
            return "Similar take \"\(match.name)\" is already in your Library."
        }

        let allSongs = (await songs.observeSongs(filter: .all).firstValue()) ?? []
        for song in allSongs {
            let songTakes = (await takes.observeForSong(songId: song.id).firstValue()) ?? []
            if let match = findMatchingTake(
                in: songTakes,
                takeName: takeName,
                byteSize: byteSize,
                durationMs: durationMs,
                contentHash: contentHash,
                isMidi: isMidi
            ) {
                return "Similar take \"\(match.name)\" already exists in \"\(song.name)\"."
            }
        }
        return nil
    }

    private func findMatchingTake(
        in candidates: [Take],
        takeName: String,
        byteSize: Int64,
        durationMs: Int64,
        contentHash: String,
        isMidi: Bool
    ) -> Take? {
        for existing in candidates {
            let existingRelPath = isMidi ? existing.midi?.relativePath : existing.audio?.relativePath
            let existingSize = isMidi ? existing.midi?.byteSize : existing.audio?.byteSize

            if let existingRelPath, existingSize == byteSize {
                let existingURL = files.fileURL(for: existingRelPath)
                if let diskHash = Self.sha256Hex(ofFileAt: existingURL), diskHash == contentHash {
                    return existing
                }
            }
            if existingSize == byteSize {
                return existing
            }
            if existing.name.compare(takeName, options: .caseInsensitive) == .orderedSame &&
                abs(existing.durationMs - durationMs) <= 1_500 {
                return existing
            }
        }
        return nil
    }

    private func recordCommittedHash(_ hash: String, label: String) {
        guard !hash.isEmpty else { return }
        hashLock.lock()
        committedContentHashes[hash] = label
        hashLock.unlock()
    }

    private func lookupCommittedHash(_ hash: String) -> String? {
        hashLock.lock()
        defer { hashLock.unlock() }
        return committedContentHashes[hash]
    }

    // MARK: - Commit Importers

    private func importZipArchive(
        zipURL: URL,
        displayName: String,
        targetSongId: String?
    ) async throws -> ImportResult {
        let extractDir = files.tmpDir().appendingPathComponent("zip-extract-\(ids.newId())", isDirectory: true)
        try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: extractDir)
        }

        let extracted = try Self.extractZipArchive(at: zipURL, into: extractDir)

        if let manifest = extracted.manifest {
            return try await importManifestBundle(
                manifest: manifest,
                lyricsTxt: extracted.lyricsText,
                notesTxt: extracted.notesText,
                extractedFilesByEntryPath: extracted.filesByEntryPath,
                targetSongId: targetSongId
            )
        }

        let stripped = Self.stripArchiveExtension(displayName)
        let baseSongName = stripped.isEmpty ? "Imported Song" : stripped
        let destSong: Song
        if let targetSongId, let existing = await songs.getSong(songId: targetSongId) {
            destSong = existing
        } else {
            let uniqueName = await uniqueSongName(baseSongName)
            destSong = try await songs.create(name: uniqueName, adoptTakeId: nil).get()
        }

        var takeCount = 0
        var sectionCount = 0
        for (entryPath, fileURL) in extracted.filesByEntryPath.sorted(by: { $0.key < $1.key }) {
            let entryName = (entryPath as NSString).lastPathComponent
            if entryName.hasPrefix(".") { continue }
            let ext = (entryName as NSString).pathExtension.lowercased()
            if Self.audioExtensions.contains(ext) {
                let magic = Self.readMagicBytes(url: fileURL, count: 12)
                if !Self.isUnsupportedAudioCodec(ext: ext, mimeType: nil, magic: magic) {
                    if (try? await importStandaloneAudio(
                        tempURL: fileURL,
                        displayName: entryName,
                        ext: ext,
                        mimeType: nil,
                        magic: magic,
                        targetSongId: destSong.id
                    )) != nil {
                        takeCount += 1
                    }
                }
            } else if Self.midiExtensions.contains(ext) {
                if (try? await importStandaloneMidi(
                    tempURL: fileURL,
                    displayName: entryName,
                    targetSongId: destSong.id
                )) != nil {
                    takeCount += 1
                }
            } else if ext == "txt" {
                if let text = try? String(contentsOf: fileURL, encoding: .utf8) {
                    sectionCount += await insertParsedSectionsIntoSong(songId: destSong.id, text: text)
                }
            }
        }

        if takeCount == 0 && sectionCount == 0 {
            throw DomainException(DataError.invalidInput(reason: "No recognizable audio takes or lyrics found in the archive."))
        }

        return .songBundleImported(
            songId: destSong.id,
            songName: destSong.name,
            takeCount: takeCount,
            sectionCount: sectionCount,
            noteCount: 0
        )
    }

    private func importManifestBundle(
        manifest: SongBundleManifest,
        lyricsTxt: String?,
        notesTxt: String?,
        extractedFilesByEntryPath: [String: URL],
        targetSongId: String?
    ) async throws -> ImportResult {
        let destSong: Song
        if let targetSongId, let existing = await songs.getSong(songId: targetSongId) {
            destSong = existing
        } else {
            let trimmedName = manifest.song.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedName = await uniqueSongName(trimmedName.isEmpty ? "Imported Song" : trimmedName)
            let created = try await songs.create(name: resolvedName, adoptTakeId: nil).get()
            let desiredStatus = SongStatus(rawValue: manifest.song.status) ?? .ongoing
            if desiredStatus != .ongoing {
                _ = await songs.setStatus(songId: created.id, status: desiredStatus)
            }
            if manifest.song.favorite {
                _ = await songs.toggleFavorite(songId: created.id)
            }
            destSong = await songs.getSong(songId: created.id) ?? created
        }

        // 1. Restore Lyrics Sections
        let parsedTxtSections = lyricsTxt.map { Self.parsePlainTextLyrics($0) } ?? []
        var importedSectionsCount = 0

        if !manifest.sections.isEmpty {
            let sortedSections = manifest.sections.sorted { $0.sortOrder < $1.sortOrder }
            let hasManifestBodies = sortedSections.contains { !$0.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            for (index, secInfo) in sortedSections.enumerated() {
                let tag = SectionTag(rawValue: secInfo.tag) ?? .verse
                let customLabel = secInfo.customLabel ?? (tag == .custom ? secInfo.label : nil)
                let body: String
                if hasManifestBodies {
                    body = secInfo.bodyText
                } else if index < parsedTxtSections.count {
                    body = parsedTxtSections[index].bodyText
                } else {
                    body = parsedTxtSections.first { $0.label.caseInsensitiveCompare(secInfo.label) == .orderedSame }?.bodyText ?? ""
                }
                if case .success(let createdSec) = await lyrics.insertSection(
                    songId: destSong.id,
                    tag: tag,
                    customLabel: customLabel,
                    atIndex: nil
                ) {
                    if !body.isEmpty {
                        _ = await lyrics.updateSectionText(sectionId: createdSec.id, bodyText: body)
                    }
                    importedSectionsCount += 1
                }
            }
        } else if !parsedTxtSections.isEmpty {
            for parsed in parsedTxtSections {
                if case .success(let createdSec) = await lyrics.insertSection(
                    songId: destSong.id,
                    tag: parsed.tag,
                    customLabel: parsed.customLabel,
                    atIndex: nil
                ) {
                    if !parsed.bodyText.isEmpty {
                        _ = await lyrics.updateSectionText(sectionId: createdSec.id, bodyText: parsed.bodyText)
                    }
                    importedSectionsCount += 1
                }
            }
        }

        // 2. Restore Audio & MIDI Takes
        let fm = FileManager.default
        var importedTakesCount = 0
        for takeInfo in manifest.takes.sorted(by: { $0.createdAtMillis < $1.createdAtMillis }) {
            guard let audioPathInZip = takeInfo.audioFile,
                  let extractedAudioURL = extractedFilesByEntryPath[audioPathInZip] else {
                continue
            }

            let newTakeId = ids.newId()
            _ = files.takeDir(takeId: newTakeId)

            let ext = (takeInfo.exportFormat ?? (audioPathInZip as NSString).pathExtension).lowercased()
            let (storedRelPath, storedMime) = Self.storedPathAndMime(takeId: newTakeId, ext: ext.isEmpty ? "wav" : ext)
            let dstURL = files.fileURL(for: storedRelPath)
            try fm.createDirectory(at: dstURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: dstURL.path) {
                try? fm.removeItem(at: dstURL)
            }
            try fm.copyItem(at: extractedAudioURL, to: dstURL)

            let audioSize = (try? fm.attributesOfItem(atPath: dstURL.path)[.size] as? NSNumber)?.int64Value ?? 0
            let midiAsset: MidiAsset?
            if let midiPathInZip = takeInfo.midiFile,
               let extractedMidiURL = extractedFilesByEntryPath[midiPathInZip] {
                let midiRel = TakePaths.midi(newTakeId)
                let midiDstURL = files.fileURL(for: midiRel)
                try fm.createDirectory(at: midiDstURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: midiDstURL.path) {
                    try? fm.removeItem(at: midiDstURL)
                }
                try fm.copyItem(at: extractedMidiURL, to: midiDstURL)
                let midiSize = (try? fm.attributesOfItem(atPath: midiDstURL.path)[.size] as? NSNumber)?.int64Value ?? 0
                let midiEvents = (try? Data(contentsOf: midiDstURL)).map { PianoNoteAnalyzer.readSmfBytes($0).count } ?? 0
                midiAsset = MidiAsset(
                    id: ids.newId(),
                    takeId: newTakeId,
                    relativePath: midiRel,
                    ppq: MidiTiming.ppq,
                    byteSize: midiSize,
                    eventCount: max(1, midiEvents)
                )
            } else {
                midiAsset = nil
            }

            let durationMs = takeInfo.durationMs > 0
                ? takeInfo.durationMs
                : Self.probeDurationMs(fileURL: dstURL, mimeType: storedMime, byteSize: audioSize)
            let peaksRel = generatePeaksForTake(
                takeId: newTakeId,
                storedRelPath: storedRelPath,
                storedMime: storedMime,
                durationMs: durationMs,
                byteSize: audioSize
            )

            let takeType = TakeType(rawValue: takeInfo.type) ?? (midiAsset != nil ? .piano : .voice)
            let qualityMode: QualityMode = (storedMime == AudioFormat.mimeFlac || storedMime == AudioFormat.mimeWav)
                ? .lossless
                : .standard
            let trimmedTakeName = takeInfo.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let takeName: String
            if trimmedTakeName.isEmpty {
                takeName = await takes.nextDefaultName(type: takeType)
            } else {
                takeName = trimmedTakeName
            }

            let draft = TakeDraft(
                takeId: newTakeId,
                name: takeName,
                type: takeType,
                songId: destSong.id,
                newSongName: nil,
                audio: CapturedAudio(
                    takeId: newTakeId,
                    relativePath: storedRelPath,
                    frames: max(1, (durationMs * Int64(AudioFormat.sampleRate)) / 1_000),
                    byteSize: audioSize,
                    peaksPath: peaksRel
                ),
                midi: midiAsset,
                qualityMode: qualityMode
            )
            if case .success = await takes.commit(draft: draft) {
                _ = await takes.markTranscoded(
                    takeId: newTakeId,
                    storedRelativePath: storedRelPath,
                    mimeType: storedMime,
                    byteSize: audioSize
                )
                importedTakesCount += 1
            }
        }

        // 3. Restore Notes
        let parsedNotes = notesTxt.map { Self.parsePlainTextNotes($0) } ?? []
        var importedNotesCount = 0
        if !manifest.notes.isEmpty {
            let hasNoteBodies = manifest.notes.contains { !$0.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            for (index, noteInfo) in manifest.notes.enumerated() {
                let rawBody: String
                if hasNoteBodies {
                    rawBody = noteInfo.bodyText
                } else if index < parsedNotes.count {
                    rawBody = parsedNotes[index]
                } else {
                    rawBody = ""
                }
                let body = rawBody.trimmingCharacters(in: .whitespacesAndNewlines)
                if !body.isEmpty {
                    if case .success = await notes.create(draft: NoteDraft(songId: destSong.id, bodyText: body)) {
                        importedNotesCount += 1
                    }
                }
            }
        } else if !parsedNotes.isEmpty {
            for body in parsedNotes {
                let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    if case .success = await notes.create(draft: NoteDraft(songId: destSong.id, bodyText: trimmed)) {
                        importedNotesCount += 1
                    }
                }
            }
        }

        return .songBundleImported(
            songId: destSong.id,
            songName: destSong.name,
            takeCount: importedTakesCount,
            sectionCount: importedSectionsCount,
            noteCount: importedNotesCount
        )
    }

    private func importStandaloneAudio(
        tempURL: URL,
        displayName: String,
        ext: String,
        mimeType: String?,
        magic: [UInt8],
        targetSongId: String?
    ) async throws -> ImportResult {
        let resolvedExt = Self.resolveAudioExtension(ext: ext, mimeType: mimeType, magic: magic)
        if Self.isUnsupportedAudioCodec(ext: resolvedExt, mimeType: mimeType, magic: magic) {
            throw DomainException(DataError.io(detail: "Unsupported audio codec: .\(resolvedExt) is not supported on iOS"))
        }

        let newTakeId = ids.newId()
        _ = files.takeDir(takeId: newTakeId)

        let (storedRelPath, storedMime) = Self.storedPathAndMime(takeId: newTakeId, ext: resolvedExt)
        let dstURL = files.fileURL(for: storedRelPath)
        let fm = FileManager.default
        try fm.createDirectory(at: dstURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: dstURL.path) {
            try? fm.removeItem(at: dstURL)
        }
        try fm.copyItem(at: tempURL, to: dstURL)

        let byteSize = (try? fm.attributesOfItem(atPath: dstURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        let durationMs = max(Int64(1_000), Self.probeDurationMs(fileURL: dstURL, mimeType: storedMime, byteSize: byteSize))
        let peaksRel = generatePeaksForTake(
            takeId: newTakeId,
            storedRelPath: storedRelPath,
            storedMime: storedMime,
            durationMs: durationMs,
            byteSize: byteSize
        )

        let rawBaseName = ((displayName as NSString).deletingPathExtension)
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let baseName: String
        if rawBaseName.isEmpty {
            baseName = await takes.nextDefaultName(type: .voice)
        } else {
            baseName = rawBaseName
        }

        let qualityMode: QualityMode = (storedMime == AudioFormat.mimeFlac || storedMime == AudioFormat.mimeWav)
            ? .lossless
            : .standard

        let validSongId: String?
        if let targetSongId, await songs.getSong(songId: targetSongId) != nil {
            validSongId = targetSongId
        } else {
            validSongId = nil
        }

        let draft = TakeDraft(
            takeId: newTakeId,
            name: baseName,
            type: .voice,
            songId: validSongId,
            newSongName: nil,
            audio: CapturedAudio(
                takeId: newTakeId,
                relativePath: storedRelPath,
                frames: max(1, (durationMs * Int64(AudioFormat.sampleRate)) / 1_000),
                byteSize: byteSize,
                peaksPath: peaksRel
            ),
            midi: nil,
            qualityMode: qualityMode
        )

        _ = try await takes.commit(draft: draft).get()
        _ = try await takes.markTranscoded(
            takeId: newTakeId,
            storedRelativePath: storedRelPath,
            mimeType: storedMime,
            byteSize: byteSize
        ).get()

        return .takeImported(
            takeId: newTakeId,
            takeName: baseName,
            songId: validSongId,
            durationMs: durationMs,
            isMidi: false
        )
    }

    private func importStandaloneMidi(
        tempURL: URL,
        displayName: String,
        targetSongId: String?
    ) async throws -> ImportResult {
        let newTakeId = ids.newId()
        _ = files.takeDir(takeId: newTakeId)

        let fm = FileManager.default
        let midiRel = TakePaths.midi(newTakeId)
        let midiDstURL = files.fileURL(for: midiRel)
        try fm.createDirectory(at: midiDstURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: midiDstURL.path) {
            try? fm.removeItem(at: midiDstURL)
        }
        try fm.copyItem(at: tempURL, to: midiDstURL)

        let midiData = try Data(contentsOf: midiDstURL)
        let events = PianoNoteAnalyzer.readSmfBytes(midiData)
        let timeline = PianoNoteAnalyzer.analyzeEvents(events)
        let durationMs = min(max(timeline.notes.map(\.endMs).max() ?? 4_000, 1_000), 600_000)

        // Generate a lightweight silent 8 kHz 16-bit mono WAV so PlaybackController can play/scrub the timeline.
        let wavRel = TakePaths.wav(newTakeId)
        let wavDstURL = files.fileURL(for: wavRel)
        try Self.writeSilentWav(to: wavDstURL, durationMs: durationMs, sampleRate: 8_000)
        let wavSize = (try? fm.attributesOfItem(atPath: wavDstURL.path)[.size] as? NSNumber)?.int64Value ?? 0

        // Build synthetic waveform peaks reflecting MIDI note density.
        let peaksRel = TakePaths.peaks(newTakeId)
        let peaksURL = files.fileURL(for: peaksRel)
        let reducer = PeakReducer(onAmplitude: { _ in })
        let totalSamples = min(max(Int(durationMs * 48), 4_800), 96_000)
        var synthetic = [Int16](repeating: 0, count: totalSamples)
        if !timeline.notes.isEmpty && durationMs > 0 {
            for note in timeline.notes {
                let startIdx = min(max(Int((note.startMs * Int64(totalSamples)) / durationMs), 0), totalSamples - 1)
                let endIdx = min(max(Int((note.endMs * Int64(totalSamples)) / durationMs), startIdx), totalSamples - 1)
                let clampedVel = min(max(note.velocity, 24), 127)
                let amp = Int16(min(clampedVel * 180, 24_000))
                for k in startIdx...endIdx {
                    if abs(Int(synthetic[k])) < Int(amp) {
                        synthetic[k] = amp
                    }
                }
            }
        }
        reducer.consume(synthetic)
        try reducer.writePeaksFile(to: peaksURL)

        let rawBaseName = ((displayName as NSString).deletingPathExtension)
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let baseName: String
        if rawBaseName.isEmpty {
            baseName = await takes.nextDefaultName(type: .piano)
        } else {
            baseName = rawBaseName
        }

        let validSongId: String?
        if let targetSongId, await songs.getSong(songId: targetSongId) != nil {
            validSongId = targetSongId
        } else {
            validSongId = nil
        }

        let midiAsset = MidiAsset(
            id: ids.newId(),
            takeId: newTakeId,
            relativePath: midiRel,
            ppq: MidiTiming.ppq,
            byteSize: Int64(midiData.count),
            eventCount: max(1, events.count)
        )
        let draft = TakeDraft(
            takeId: newTakeId,
            name: baseName,
            type: .piano,
            songId: validSongId,
            newSongName: nil,
            audio: CapturedAudio(
                takeId: newTakeId,
                relativePath: wavRel,
                frames: max(1, (durationMs * Int64(AudioFormat.sampleRate)) / 1_000),
                byteSize: wavSize,
                peaksPath: peaksRel
            ),
            midi: midiAsset,
            qualityMode: .lossless
        )

        _ = try await takes.commit(draft: draft).get()
        _ = try await takes.markTranscoded(
            takeId: newTakeId,
            storedRelativePath: wavRel,
            mimeType: AudioFormat.mimeWav,
            byteSize: wavSize
        ).get()

        return .takeImported(
            takeId: newTakeId,
            takeName: baseName,
            songId: validSongId,
            durationMs: durationMs,
            isMidi: true
        )
    }

    private func importStandaloneLyrics(
        tempURL: URL,
        displayName: String,
        targetSongId: String?
    ) async throws -> ImportResult {
        let rawText = try String(contentsOf: tempURL, encoding: .utf8)
        if rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw DomainException(DataError.invalidInput(reason: "The text file is empty."))
        }

        let split = Self.splitBeforeNotesMarker(rawText)
        var docName = (displayName as NSString).deletingPathExtension
        if docName.hasSuffix("_Lyrics") {
            docName = String(docName.dropLast("_Lyrics".count))
        }
        docName = docName.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if docName.isEmpty { docName = "Imported Lyrics" }

        let validSongId: String?
        if let targetSongId, await songs.getSong(songId: targetSongId) != nil {
            validSongId = targetSongId
        } else {
            validSongId = nil
        }

        if let validSongId {
            let sectionCount = await insertParsedSectionsIntoSong(songId: validSongId, text: split.main)
            if !split.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                for noteBody in Self.parsePlainTextNotes(split.notes) {
                    let trimmed = noteBody.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        _ = await notes.create(draft: NoteDraft(songId: validSongId, bodyText: trimmed))
                    }
                }
            }
            let doc = try await lyrics.ensureDocument(songId: validSongId).get()
            return .lyricsImported(
                documentId: doc.id,
                documentName: docName,
                songId: validSongId,
                sectionCount: sectionCount
            )
        }

        let parsed = Self.parsePlainTextLyrics(split.main)
        let standalone = try await lyrics.createStandalone(name: docName).get()
        let firstSec = standalone.sections.first
        var count = 0

        if !parsed.isEmpty {
            for (index, p) in parsed.enumerated() {
                if index == 0, let firstSec {
                    if p.tag != firstSec.tag || p.customLabel != firstSec.customLabel {
                        _ = await lyrics.updateSectionTag(sectionId: firstSec.id, tag: p.tag, customLabel: p.customLabel)
                    }
                    _ = await lyrics.updateSectionText(sectionId: firstSec.id, bodyText: p.bodyText)
                    count += 1
                } else if case .success(let sec) = await lyrics.insertSectionInDocument(
                    documentId: standalone.id,
                    tag: p.tag,
                    customLabel: p.customLabel,
                    atIndex: nil
                ) {
                    _ = await lyrics.updateSectionText(sectionId: sec.id, bodyText: p.bodyText)
                    count += 1
                }
            }
        } else if let firstSec {
            _ = await lyrics.updateSectionText(
                sectionId: firstSec.id,
                bodyText: split.main.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            count = 1
        }

        return .lyricsImported(
            documentId: standalone.id,
            documentName: standalone.name,
            songId: nil,
            sectionCount: count
        )
    }

    private func insertParsedSectionsIntoSong(songId: String, text: String) async -> Int {
        let parsed = Self.parsePlainTextLyrics(text)
        var count = 0
        for p in parsed {
            if case .success(let sec) = await lyrics.insertSection(
                songId: songId,
                tag: p.tag,
                customLabel: p.customLabel,
                atIndex: nil
            ) {
                if !p.bodyText.isEmpty {
                    _ = await lyrics.updateSectionText(sectionId: sec.id, bodyText: p.bodyText)
                }
                count += 1
            }
        }
        return count
    }

    private func uniqueSongName(_ baseName: String) async -> String {
        let trimmed = baseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? "Imported Song" : trimmed
        if !(await songs.nameExists(base, excludeId: nil)) {
            return base
        }
        let imported = "\(base) (imported)"
        if !(await songs.nameExists(imported, excludeId: nil)) {
            return imported
        }
        var i = 2
        while await songs.nameExists("\(base) (imported \(i))", excludeId: nil) {
            i += 1
        }
        return "\(base) (imported \(i))"
    }

    private func generatePeaksForTake(
        takeId: String,
        storedRelPath: String,
        storedMime: String,
        durationMs: Int64,
        byteSize: Int64
    ) -> String {
        let peaksRel = TakePaths.peaks(takeId)
        let peaksURL = files.fileURL(for: peaksRel)
        let reducer = PeakReducer(onAmplitude: { _ in })

        let source = ExportSource(
            takeId: takeId,
            relativePath: storedRelPath,
            mimeType: storedMime,
            isLossless: storedMime == AudioFormat.mimeFlac || storedMime == AudioFormat.mimeWav,
            durationMs: durationMs,
            byteSize: byteSize
        )

        var decodedOk = false
        do {
            try pcmDecoder.decode(source: source, onPcm: { buf in
                if let base = buf.baseAddress, buf.count > 0 {
                    reducer.consume(base, count: buf.count)
                }
            })
            decodedOk = !reducer.peaksSnapshot().isEmpty
        } catch {
            decodedOk = false
        }

        if !decodedOk {
            let srcURL = files.fileURL(for: storedRelPath)
            let rawBytes: Data
            if let handle = try? FileHandle(forReadingFrom: srcURL) {
                rawBytes = (try? handle.read(upToCount: 8192)) ?? Data()
                try? handle.close()
            } else {
                rawBytes = Data()
            }
            var synthetic = [Int16](repeating: 0, count: 48_000)
            for i in 0..<synthetic.count {
                let b = rawBytes.isEmpty ? 32 : Int(Int8(bitPattern: rawBytes[i % rawBytes.count]))
                synthetic[i] = Int16((abs(b) * 180) % 24_000)
            }
            reducer.consume(synthetic)
        }

        try? reducer.writePeaksFile(to: peaksURL)
        return peaksRel
    }

    // MARK: - Synchronous ZIPFoundation Local Scope Helpers

    private struct ZipInspectionResult: Sendable {
        let manifest: SongBundleManifest?
        let genericAudioOrMidiCount: Int
        let genericLyricsCount: Int
    }

    private struct ZipExtractionResult: Sendable {
        let manifest: SongBundleManifest?
        let lyricsText: String?
        let notesText: String?
        let filesByEntryPath: [String: URL]
    }

    private static func inspectZipArchive(at archiveURL: URL) throws -> ZipInspectionResult {
        let archive = try Archive(url: archiveURL, accessMode: .read)
        if let manifestEntry = archive["song.json"] {
            var data = Data()
            _ = try archive.extract(manifestEntry, bufferSize: 16 * 1024) { chunk in
                data.append(chunk)
            }
            let manifest = try SongBundleManifest.makeDecoder().decode(SongBundleManifest.self, from: data)
            return ZipInspectionResult(manifest: manifest, genericAudioOrMidiCount: 0, genericLyricsCount: 0)
        }

        var audioCount = 0
        var txtCount = 0
        for entry in archive {
            guard entry.type == .file else { continue }
            if entry.path.hasPrefix("__MACOSX/") { continue }
            let name = (entry.path as NSString).lastPathComponent
            if name.hasPrefix(".") { continue }
            let ext = (name as NSString).pathExtension.lowercased()
            if audioExtensions.contains(ext) || midiExtensions.contains(ext) {
                audioCount += 1
            } else if ext == "txt" {
                txtCount += 1
            }
        }
        return ZipInspectionResult(manifest: nil, genericAudioOrMidiCount: audioCount, genericLyricsCount: txtCount)
    }

    private static func extractZipArchive(at archiveURL: URL, into directory: URL) throws -> ZipExtractionResult {
        let archive = try Archive(url: archiveURL, accessMode: .read)
        let fm = FileManager.default

        var manifest: SongBundleManifest?
        var lyricsText: String?
        var notesText: String?
        var filesByEntryPath: [String: URL] = [:]

        for entry in archive {
            guard entry.type == .file else { continue }
            if entry.path.hasPrefix("__MACOSX/") { continue }
            let name = (entry.path as NSString).lastPathComponent
            if name.hasPrefix(".") { continue }

            if entry.path == "song.json" {
                var data = Data()
                _ = try archive.extract(entry, bufferSize: 16 * 1024) { chunk in
                    data.append(chunk)
                }
                manifest = try SongBundleManifest.makeDecoder().decode(SongBundleManifest.self, from: data)
            } else if entry.path == "lyrics.txt" {
                var data = Data()
                _ = try archive.extract(entry, bufferSize: 16 * 1024) { chunk in
                    data.append(chunk)
                }
                lyricsText = String(data: data, encoding: .utf8)
            } else if entry.path == "notes.txt" {
                var data = Data()
                _ = try archive.extract(entry, bufferSize: 16 * 1024) { chunk in
                    data.append(chunk)
                }
                notesText = String(data: data, encoding: .utf8)
            } else {
                // Sanitize relative entry path to stay confined inside `directory`.
                let sanitized = entry.path
                    .split(separator: "/")
                    .filter { !$0.isEmpty && $0 != "." && $0 != ".." }
                    .joined(separator: "/")
                guard !sanitized.isEmpty else { continue }
                let dstURL = directory.appendingPathComponent(sanitized, isDirectory: false)
                try fm.createDirectory(at: dstURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: dstURL.path) {
                    try? fm.removeItem(at: dstURL)
                }
                _ = try archive.extract(entry, to: dstURL, bufferSize: 16 * 1024)
                filesByEntryPath[entry.path] = dstURL
            }
        }

        return ZipExtractionResult(
            manifest: manifest,
            lyricsText: lyricsText,
            notesText: notesText,
            filesByEntryPath: filesByEntryPath
        )
    }

    // MARK: - Streaming, Hashing & Parsing Utilities

    private struct StreamCopyResult: Sendable {
        let byteSize: Int64
        let sha256Hex: String
    }

    private static func streamToTempFileAndHash(stream: InputStream, destinationURL: URL) throws -> StreamCopyResult {
        let fm = FileManager.default
        try fm.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destinationURL.path) {
            try? fm.removeItem(at: destinationURL)
        }
        fm.createFile(atPath: destinationURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: destinationURL)
        defer { try? handle.close() }

        stream.open()
        defer { stream.close() }

        var hasher = SHA256()
        var totalBytes: Int64 = 0
        let bufferSize = 16 * 1024
        var buffer = [UInt8](repeating: 0, count: bufferSize)

        while true {
            let bytesRead = buffer.withUnsafeMutableBytes { ptr -> Int in
                guard let base = ptr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return -1 }
                return stream.read(base, maxLength: bufferSize)
            }
            if bytesRead < 0 {
                throw stream.streamError ?? DomainException(DataError.io(detail: "Failed reading import stream."))
            }
            if bytesRead == 0 {
                break
            }
            let chunk = Data(bytes: buffer, count: bytesRead)
            try handle.write(contentsOf: chunk)
            hasher.update(data: chunk)
            totalBytes += Int64(bytesRead)
        }
        try handle.synchronize()

        let digest = hasher.finalize()
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return StreamCopyResult(byteSize: totalBytes, sha256Hex: hex)
    }

    private static func sha256Hex(ofFileAt url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            guard let chunk = try? handle.read(upToCount: 16 * 1024), !chunk.isEmpty else {
                break
            }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func writeSilentWav(to fileURL: URL, durationMs: Int64, sampleRate: Int = 8_000) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let numSamples = max(Int64(sampleRate), (durationMs * Int64(sampleRate)) / 1_000)
        let dataSize = numSamples * 2
        let header = WavHeader.makeHeader(
            pcmBytes: dataSize,
            sampleRate: sampleRate,
            channels: 1,
            bitDepth: 16
        )

        let partURL = fileURL.appendingPathExtension("part")
        if fm.fileExists(atPath: partURL.path) {
            try? fm.removeItem(at: partURL)
        }
        try header.write(to: partURL)

        let handle = try FileHandle(forUpdating: partURL)
        defer { try? handle.close() }
        try handle.seekToEnd()

        let zeros = Data(repeating: 0, count: 8 * 1024)
        var remaining = Int(dataSize)
        while remaining > 0 {
            let chunkSize = min(remaining, zeros.count)
            if chunkSize == zeros.count {
                try handle.write(contentsOf: zeros)
            } else {
                try handle.write(contentsOf: zeros.prefix(chunkSize))
            }
            remaining -= chunkSize
        }
        try handle.synchronize()

        if fm.fileExists(atPath: fileURL.path) {
            _ = try fm.replaceItemAt(fileURL, withItemAt: partURL)
        } else {
            try fm.moveItem(at: partURL, to: fileURL)
        }
    }

    private static func moveReplacing(from source: URL, to destination: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            try? fm.removeItem(at: destination)
        }
        do {
            try fm.moveItem(at: source, to: destination)
        } catch {
            try fm.copyItem(at: source, to: destination)
            try? fm.removeItem(at: source)
        }
    }

    private static func readMagicBytes(url: URL, count: Int) -> [UInt8] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: count)) ?? Data()
        return [UInt8](data)
    }

    private static func cleanFileName(_ raw: String) -> String {
        let normalized = raw.replacingOccurrences(of: "\\", with: "/")
        let last = (normalized as NSString).lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        return last.isEmpty ? "Imported" : last
    }

    private static func stripArchiveExtension(_ name: String) -> String {
        var s = name
        for suffix in [".bin", ".songpad", ".zip"] {
            if s.hasSuffix(suffix) {
                s = String(s.dropLast(suffix.count))
            }
        }
        if s.hasPrefix("Export_") {
            s = String(s.dropFirst("Export_".count))
        }
        if let regex = try? NSRegularExpression(pattern: "_\\d{8}-\\d{4}$") {
            let range = NSRange(s.startIndex..<s.endIndex, in: s)
            s = regex.stringByReplacingMatches(in: s, range: range, withTemplate: "")
        }
        return s.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func splitBeforeNotesMarker(_ text: String) -> (main: String, notes: String) {
        let marker = "\n--- Notes ---\n"
        if let range = text.range(of: marker) {
            return (String(text[..<range.lowerBound]), String(text[range.upperBound...]))
        }
        return (text, "")
    }

    // MARK: - Format Detection & Probing

    public static func isZipMagic(_ magic: [UInt8]) -> Bool {
        guard magic.count >= 4 else { return false }
        let isPK = magic[0] == 0x50 && magic[1] == 0x4B
        return isPK && ((magic[2] == 0x03 && magic[3] == 0x04) || (magic[2] == 0x05 && magic[3] == 0x06))
    }

    public static func isMidiMagicOrExtension(magic: [UInt8], ext: String, mimeType: String?) -> Bool {
        if midiExtensions.contains(ext) { return true }
        if let lower = mimeType?.lowercased(),
           lower == "audio/midi" || lower == "audio/x-midi" || lower == "audio/sp-midi" {
            return true
        }
        return magic.count >= 4
            && magic[0] == 0x4D && magic[1] == 0x54 && magic[2] == 0x68 && magic[3] == 0x64 // "MThd"
    }

    public static func isAudioMagicOrExtension(magic: [UInt8], ext: String, mimeType: String?) -> Bool {
        if audioExtensions.contains(ext) { return true }
        if let lower = mimeType?.lowercased(), lower.hasPrefix("audio/") { return true }
        if magic.count >= 4 {
            if magic[0] == 0x52 && magic[1] == 0x49 && magic[2] == 0x46 && magic[3] == 0x46 { return true } // RIFF
            if magic[0] == 0x66 && magic[1] == 0x4C && magic[2] == 0x61 && magic[3] == 0x43 { return true } // fLaC
            if magic[0] == 0x4F && magic[1] == 0x67 && magic[2] == 0x67 && magic[3] == 0x53 { return true } // OggS
            if magic[0] == 0x49 && magic[1] == 0x44 && magic[2] == 0x33 { return true } // ID3
            if magic[0] == 0xFF && (magic[1] & 0xE0) == 0xE0 { return true } // MP3 frame sync
        }
        if magic.count >= 8 {
            if magic[4] == 0x66 && magic[5] == 0x74 && magic[6] == 0x79 && magic[7] == 0x70 { return true } // ftyp
        }
        return false
    }

    public static func isUnsupportedAudioCodec(ext: String, mimeType: String?, magic: [UInt8]) -> Bool {
        if unsupportedAudioExtensions.contains(ext.lowercased()) {
            return true
        }
        if let lower = mimeType?.lowercased() {
            if lower == "audio/ogg"
                || lower == "application/ogg"
                || lower.contains("vorbis")
                || lower.contains("opus")
                || lower.contains("x-ms-wma") {
                return true
            }
        }
        if magic.count >= 4 && magic[0] == 0x4F && magic[1] == 0x67 && magic[2] == 0x67 && magic[3] == 0x53 {
            return true
        }
        return false
    }

    private static func resolveAudioExtension(ext: String, mimeType: String?, magic: [UInt8]) -> String {
        if audioExtensions.contains(ext) { return ext }
        if magic.count >= 4 {
            if magic[0] == 0x4F && magic[1] == 0x67 && magic[2] == 0x67 && magic[3] == 0x53 { return "ogg" }
            if magic[0] == 0x52 && magic[1] == 0x49 && magic[2] == 0x46 && magic[3] == 0x46 { return "wav" }
            if magic[0] == 0x66 && magic[1] == 0x4C && magic[2] == 0x61 && magic[3] == 0x43 { return "flac" }
            if magic[0] == 0x49 && magic[1] == 0x44 && magic[2] == 0x33 { return "mp3" }
            if magic[0] == 0xFF && (magic[1] & 0xE0) == 0xE0 { return "mp3" }
        }
        if magic.count >= 8 && magic[4] == 0x66 && magic[5] == 0x74 && magic[6] == 0x79 && magic[7] == 0x70 {
            return "m4a"
        }
        switch mimeType?.lowercased() {
        case "audio/ogg", "application/ogg": return "ogg"
        case "audio/opus": return "opus"
        case "audio/flac", "audio/x-flac": return "flac"
        case "audio/wav", "audio/x-wav", "audio/wave": return "wav"
        case "audio/mpeg", "audio/mp3": return "mp3"
        default: return "m4a"
        }
    }

    private static func storedPathAndMime(takeId: String, ext: String) -> (String, String) {
        switch ext.lowercased() {
        case "flac": return (TakePaths.flac(takeId), AudioFormat.mimeFlac)
        case "wav": return (TakePaths.wav(takeId), AudioFormat.mimeWav)
        case "mp3": return (TakePaths.mp3(takeId), AudioFormat.mimeMp3)
        case "pcm": return (TakePaths.pcm(takeId), AudioFormat.mimeRawPcm)
        default: return (TakePaths.m4a(takeId), AudioFormat.mimeM4a)
        }
    }

    private static func probeDurationMs(fileURL: URL, mimeType: String, byteSize: Int64) -> Int64 {
        if mimeType == AudioFormat.mimeRawPcm {
            return max(Int64(1_000), AudioFormat.durationMsForBytes(byteSize))
        }
        if mimeType == AudioFormat.mimeWav || fileURL.pathExtension.lowercased() == "wav" {
            if let handle = try? FileHandle(forReadingFrom: fileURL) {
                defer { try? handle.close() }
                if let header = try? handle.read(upToCount: 44), header.count >= 32 {
                    let byteRate = UInt32(header[28])
                        | (UInt32(header[29]) << 8)
                        | (UInt32(header[30]) << 16)
                        | (UInt32(header[31]) << 24)
                    if byteRate > 0 {
                        let dataBytes = max(Int64(0), byteSize - 44)
                        let ms = (dataBytes * 1_000) / Int64(byteRate)
                        if ms > 0 { return ms }
                    }
                }
            }
        }
        #if canImport(AudioToolbox)
        var extFile: ExtAudioFileRef?
        if ExtAudioFileOpenURL(fileURL as CFURL, &extFile) == noErr, let extFile {
            defer { ExtAudioFileDispose(extFile) }
            var frames: Int64 = 0
            var framesSize = UInt32(MemoryLayout<Int64>.size)
            var fileFormat = AudioStreamBasicDescription()
            var fmtSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            if ExtAudioFileGetProperty(extFile, kExtAudioFileProperty_FileLengthFrames, &framesSize, &frames) == noErr,
               ExtAudioFileGetProperty(extFile, kExtAudioFileProperty_FileDataFormat, &fmtSize, &fileFormat) == noErr,
               fileFormat.mSampleRate > 0,
               frames > 0 {
                return max(Int64(1), Int64((Double(frames) / fileFormat.mSampleRate) * 1_000.0))
            }
        }
        #endif
        let bytesPerMs: Int64 = (mimeType == AudioFormat.mimeFlac || mimeType == AudioFormat.mimeWav) ? 48 : 16
        return max(Int64(1_000), byteSize / bytesPerMs)
    }

    // MARK: - Plain-Text Lyrics & Notes Parsing

    public static func parsePlainTextLyrics(_ text: String) -> [ParsedSection] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return [] }

        let headerRegex = try? NSRegularExpression(pattern: "^\\[(.+)\\]$|^---\\s*(.+)\\s*---$")
        let lines = normalized.components(separatedBy: "\n")
        var sections: [ParsedSection] = []
        var currentHeader: String?
        var currentLines: [String] = []

        func flushCurrent() {
            let body = currentLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if currentHeader != nil || !body.isEmpty {
                let label = currentHeader ?? "Verse"
                let (tag, custom) = mapHeaderToSectionTag(label)
                sections.append(ParsedSection(label: label, tag: tag, customLabel: custom, bodyText: body))
            }
            currentLines.removeAll(keepingCapacity: true)
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            var matchedLabel: String?
            if let headerRegex {
                let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
                if let match = headerRegex.firstMatch(in: trimmed, range: range) {
                    if let r1 = Range(match.range(at: 1), in: trimmed), !r1.isEmpty {
                        matchedLabel = String(trimmed[r1]).trimmingCharacters(in: .whitespacesAndNewlines)
                    } else if let r2 = Range(match.range(at: 2), in: trimmed), !r2.isEmpty {
                        matchedLabel = String(trimmed[r2]).trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
            }

            if let matchedLabel {
                if currentHeader != nil || currentLines.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                    flushCurrent()
                } else {
                    currentLines.removeAll(keepingCapacity: true)
                }
                currentHeader = matchedLabel
            } else {
                currentLines.append(line)
            }
        }
        flushCurrent()
        return sections
    }

    private static func mapHeaderToSectionTag(_ rawHeader: String) -> (SectionTag, String?) {
        let base: String
        if let regex = try? NSRegularExpression(pattern: "\\s+\\d+$") {
            let range = NSRange(rawHeader.startIndex..<rawHeader.endIndex, in: rawHeader)
            base = regex.stringByReplacingMatches(in: rawHeader, range: range, withTemplate: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            base = rawHeader.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        switch base.lowercased() {
        case "verse": return (.verse, nil)
        case "chorus": return (.chorus, nil)
        case "bridge": return (.bridge, nil)
        case "pre-chorus", "pre chorus": return (.preChorus, nil)
        case "post-chorus", "post chorus": return (.postChorus, nil)
        case "intro": return (.intro, nil)
        case "outro": return (.outro, nil)
        default: return (.custom, rawHeader.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    public static func parsePlainTextNotes(_ text: String) -> [String] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return [] }

        let lines = normalized.components(separatedBy: "\n")
        let headerRegex = try? NSRegularExpression(pattern: "^\\[\\d{4}-\\d{2}-\\d{2}.*\\]$")

        var blocks: [[String]] = []
        var currentBlock: [String] = []

        func isTimestampHeader(_ line: String) -> Bool {
            guard let headerRegex else { return false }
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
            return headerRegex.firstMatch(in: trimmed, range: range) != nil
        }

        for i in 0..<lines.count {
            let line = lines[i]
            let prevBlank = (i > 0) && lines[i - 1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if prevBlank && isTimestampHeader(line) && !currentBlock.isEmpty {
                blocks.append(currentBlock)
                currentBlock = [line]
            } else {
                currentBlock.append(line)
            }
        }
        if !currentBlock.isEmpty {
            blocks.append(currentBlock)
        }

        return blocks.compactMap { blockLines in
            let trimmedBlock = blockLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedBlock.isEmpty else { return nil }
            let split = trimmedBlock.components(separatedBy: "\n")
            if let first = split.first, isTimestampHeader(first) {
                let body = split.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                return body.isEmpty ? nil : body
            }
            return trimmedBlock
        }
    }
}
