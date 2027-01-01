import Foundation
import SongPadModel

/// Computes `ExportSummary`, entry layout, honesty-labeled byte estimates, and `SongBundleManifest`
/// before the export job runs.
public final class ExportPlanner: Sendable {
    public struct PlannedTake: Sendable, Equatable, Hashable {
        public let take: Take
        public let source: ExportSource
        public let audioEntryPath: String
        public let midiEntryPath: String?

        public init(
            take: Take,
            source: ExportSource,
            audioEntryPath: String,
            midiEntryPath: String?
        ) {
            self.take = take
            self.source = source
            self.audioEntryPath = audioEntryPath
            self.midiEntryPath = midiEntryPath
        }
    }

    public struct Plan: Sendable, Equatable {
        public let request: ExportRequest
        public let detail: SongDetail
        public let takes: [PlannedTake]
        public let includeText: Bool
        public let summary: ExportSummary

        public init(
            request: ExportRequest,
            detail: SongDetail,
            takes: [PlannedTake],
            includeText: Bool,
            summary: ExportSummary
        ) {
            self.request = request
            self.detail = detail
            self.takes = takes
            self.includeText = includeText
            self.summary = summary
        }
    }

    private let resolver: any ExportSourceResolver
    private let clock: any Clock

    public init(
        resolver: any ExportSourceResolver,
        clock: any Clock = SystemClock.shared
    ) {
        self.resolver = resolver
        self.clock = clock
    }

    public func plan(detail: SongDetail, request: ExportRequest) async -> Plan {
        let includeAudio = request.mode != .lyricsOnly && request.mode != .midiOnly
        let includeMidiOnly = request.mode == .midiOnly
        let includeText = (request.mode == .everything || request.mode == .lyricsOnly) && request.takeId == nil

        let exportable: [Take]
        if includeAudio || includeMidiOnly {
            exportable = detail.takes
                .filter { take in
                    let matchesScope = request.takeId == nil || take.id == request.takeId
                    let hasNeededAsset = includeMidiOnly ? (take.midi != nil) : (take.isPlayable && take.audio != nil)
                    return matchesScope && hasNeededAsset
                }
                .sorted { $0.meta.createdAt < $1.meta.createdAt }
        } else {
            exportable = []
        }

        var planned: [PlannedTake] = []
        planned.reserveCapacity(exportable.count)
        for (index, take) in exportable.enumerated() {
            let resolvedSource: ExportSource?
            switch await resolver.resolve(takeId: take.id) {
            case .success(let src):
                resolvedSource = src
            case .failure:
                if includeMidiOnly, let midi = take.midi {
                    resolvedSource = ExportSource(
                        takeId: take.id,
                        relativePath: midi.relativePath,
                        mimeType: AudioFormat.mimeMidi,
                        isLossless: true,
                        durationMs: take.durationMs,
                        byteSize: midi.byteSize
                    )
                } else {
                    resolvedSource = nil
                }
            }
            guard let source = resolvedSource else { continue }

            let ext = Self.extensionFor(format: request.audioFormat, source: source)
            let prefix = String(format: "%02d", index + 1)
            let base = "\(prefix) \(SongBundleWriter.safeEntryName(take.name))"
            let midiPath: String? = ((request.mode == .everything || includeMidiOnly) && take.midi != nil)
                ? "midi/\(base).mid"
                : nil

            planned.append(
                PlannedTake(
                    take: take,
                    source: source,
                    audioEntryPath: "audio/\(base).\(ext)",
                    midiEntryPath: midiPath
                )
            )
        }

        let sections = includeText ? (detail.lyrics?.sections ?? []) : []
        let notes = includeText ? detail.notes : []

        let isDirectLyrics = request.mode == .lyricsOnly
        let isDirectSingleMidi = includeMidiOnly && planned.count == 1 && planned[0].take.midi != nil
        let isDirectSingleAudio = !isDirectLyrics && !includeMidiOnly
            && (request.takeId != nil || (request.mode == .audioTakes && planned.count == 1 && planned[0].midiEntryPath == nil))
            && planned.count == 1

        let outputFileName: String
        let outputMime: String
        if isDirectLyrics {
            outputFileName = SongBundleWriter.lyricsFileName(songName: detail.song.name)
            outputMime = "text/plain"
        } else if isDirectSingleMidi {
            let single = planned[0]
            outputFileName = SongBundleWriter.singleTakeFileName(
                songName: detail.song.name,
                takeName: single.take.name,
                extension: "mid"
            )
            outputMime = AudioFormat.mimeMidi
        } else if isDirectSingleAudio {
            let single = planned[0]
            let ext = Self.extensionFor(format: request.audioFormat, source: single.source)
            outputFileName = SongBundleWriter.singleTakeFileName(
                songName: detail.song.name,
                takeName: single.take.name,
                extension: ext
            )
            outputMime = Self.mimeTypeForExtension(ext)
        } else {
            outputFileName = SongBundleWriter.bundleFileName(
                songName: detail.song.name,
                atMillis: clock.nowMillis(),
                extension: request.bundleFormat.fileExtension
            )
            outputMime = request.bundleFormat.mimeType
        }

        let estimatedBytes: Int64
        if isDirectLyrics {
            let sum = sections.reduce(Int64(0)) { $0 + Int64($1.bodyText.utf8.count) + 24 }
                + notes.reduce(Int64(0)) { $0 + Int64($1.bodyText.utf8.count) + 32 }
            estimatedBytes = max(128, sum)
        } else if isDirectSingleMidi {
            estimatedBytes = max(64, planned[0].take.midi?.byteSize ?? 128)
        } else if isDirectSingleAudio {
            estimatedBytes = Self.estimateBytes(format: request.audioFormat, source: planned[0].source)
        } else if includeMidiOnly {
            estimatedBytes = planned.reduce(Int64(0)) { $0 + ($1.take.midi?.byteSize ?? 0) } + 1_024
        } else {
            let audioSum = planned.reduce(Int64(0)) { $0 + Self.estimateBytes(format: request.audioFormat, source: $1.source) }
            let midiSum = planned.reduce(Int64(0)) { $0 + ($1.take.midi?.byteSize ?? 0) }
            let secSum = sections.reduce(Int64(0)) { $0 + Int64($1.bodyText.utf8.count) }
            let noteSum = notes.reduce(Int64(0)) { $0 + Int64($1.bodyText.utf8.count) }
            estimatedBytes = audioSum + midiSum + secSum + noteSum + 2_048
        }

        let selectedTake = request.takeId.flatMap { id in detail.takes.first { $0.id == id } }
        let summary = ExportSummary(
            songName: detail.song.name,
            takeCount: planned.count,
            midiCount: planned.filter { $0.midiEntryPath != nil }.count,
            sectionCount: sections.count,
            noteCount: notes.count,
            losslessTakeCount: planned.filter { $0.source.isLossless }.count,
            estimatedBytes: estimatedBytes,
            outputFileName: outputFileName,
            outputMimeType: outputMime,
            selectedTakeName: selectedTake?.name,
            selectedTakeHasMidi: selectedTake?.midi != nil
        )
        return Plan(
            request: request,
            detail: detail,
            takes: planned,
            includeText: includeText,
            summary: summary
        )
    }

    public func manifest(plan: Plan, exportedAtMillis: Int64, generator: String) -> SongBundleManifest {
        let song = plan.detail.song
        let sections: [SongBundleManifest.SectionInfo] = plan.includeText
            ? (plan.detail.lyrics?.sections ?? [])
                .sorted { $0.sortOrder < $1.sortOrder }
                .map { sec in
                    SongBundleManifest.SectionInfo(
                        id: sec.id,
                        label: sec.displayLabel,
                        tag: sec.tag.rawValue,
                        sortOrder: sec.sortOrder,
                        bodyText: sec.bodyText,
                        customLabel: sec.customLabel
                    )
                }
            : []

        let notes: [SongBundleManifest.NoteInfo] = plan.includeText
            ? plan.detail.notes.map { note in
                SongBundleManifest.NoteInfo(
                    id: note.id,
                    createdAtMillis: note.meta.createdAt,
                    sectionRefId: note.sectionRefId,
                    takeRefId: note.takeRefId,
                    bodyText: note.bodyText
                )
            }
            : []

        return SongBundleManifest(
            schemaVersion: SongBundleManifest.currentSchemaVersion,
            generator: generator,
            exportedAtMillis: exportedAtMillis,
            mode: plan.request.mode.rawValue,
            song: SongBundleManifest.SongInfo(
                id: song.id,
                name: song.name,
                status: song.status.rawValue,
                favorite: song.isFavorite,
                createdAtMillis: song.createdAt,
                updatedAtMillis: song.updatedAt
            ),
            takes: plan.takes.map { p in
                SongBundleManifest.TakeInfo(
                    id: p.take.id,
                    name: p.take.name,
                    type: p.take.type.rawValue,
                    durationMs: p.take.durationMs,
                    createdAtMillis: p.take.meta.createdAt,
                    audioFile: p.audioEntryPath,
                    sourceFormat: Self.sourceLabel(mimeType: p.source.mimeType),
                    exportFormat: Self.extensionFor(format: plan.request.audioFormat, source: p.source),
                    midiFile: p.midiEntryPath
                )
            },
            sections: sections,
            notes: notes
        )
    }

    public func lyricsText(plan: Plan) -> String {
        plan.detail.lyrics?.plainText ?? ""
    }

    public func notesText(plan: Plan) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"

        return plan.detail.notes
            .sorted { $0.meta.createdAt < $1.meta.createdAt }
            .map { note in
                let date = Date(timeIntervalSince1970: TimeInterval(note.meta.createdAt) / 1000.0)
                return "[\(formatter.string(from: date))]\n\(note.bodyText)"
            }
            .joined(separator: "\n\n")
    }

    public func standaloneLyricsDocumentText(plan: Plan) -> String {
        let lyrics = lyricsText(plan: plan).trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = notesText(plan: plan).trimmingCharacters(in: .whitespacesAndNewlines)
        if !lyrics.isEmpty && !notes.isEmpty {
            return "\(lyrics)\n\n--- Notes ---\n\n\(notes)"
        }
        return !lyrics.isEmpty ? lyrics : notes
    }

    public static func extensionFor(format: ExportAudioFormat, source: ExportSource) -> String {
        switch format {
        case .stored:
            switch source.mimeType {
            case AudioFormat.mimeFlac: return "flac"
            case AudioFormat.mimeM4a: return "m4a"
            case AudioFormat.mimeMp3: return "mp3"
            case AudioFormat.mimeWav: return "wav"
            default: return "wav"
            }
        case .wav:
            return "wav"
        case .mp3:
            return "mp3"
        }
    }

    public static func mimeTypeForExtension(_ ext: String) -> String {
        switch ext.lowercased() {
        case "flac": return AudioFormat.mimeFlac
        case "m4a": return AudioFormat.mimeM4a
        case "mp3": return AudioFormat.mimeMp3
        case "wav": return AudioFormat.mimeWav
        case "mid", "midi": return AudioFormat.mimeMidi
        case "txt": return "text/plain"
        case "songpad": return AudioFormat.mimeSongpadProject
        default: return "application/zip"
        }
    }

    public static func sourceLabel(mimeType: String) -> String {
        switch mimeType {
        case AudioFormat.mimeFlac: return "flac"
        case AudioFormat.mimeM4a: return "m4a"
        case AudioFormat.mimeMp3: return "mp3"
        case AudioFormat.mimeWav: return "wav"
        case AudioFormat.mimeRawPcm: return "pcm"
        default: return mimeType
        }
    }

    public static func estimateBytes(format: ExportAudioFormat, source: ExportSource) -> Int64 {
        switch format {
        case .stored:
            if source.mimeType == AudioFormat.mimeRawPcm {
                return source.durationMs * AudioFormat.bytesPerMs + 44
            }
            return source.byteSize
        case .wav:
            return source.durationMs * AudioFormat.bytesPerMs + 44
        case .mp3:
            return source.durationMs * Int64(AudioFormat.exportMp3BitrateKbps) * 1000 / 8 / 1000
        }
    }
}
