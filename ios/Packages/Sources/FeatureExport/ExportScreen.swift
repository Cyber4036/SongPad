import SongPadModel
import SongPadUI
import SwiftUI
import UniformTypeIdentifiers

public struct ExportScreen: View {
    @Environment(\.semanticColors) private var colors

    @Bindable private var store: ExportStore
    private let songId: String
    private let takeId: String?
    private let onBack: () -> Void

    public init(
        store: ExportStore,
        songId: String,
        takeId: String? = nil,
        onBack: @escaping () -> Void
    ) {
        self.store = store
        self.songId = songId
        self.takeId = takeId
        self.onBack = onBack
    }

    public var body: some View {
        VStack(spacing: 0) {
            SongPadTopBar(
                title: takeId != nil ? "Export take" : "Export",
                onBack: onBack
            )

            ExportBodyContent(store: store)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(colors.bg.ignoresSafeArea())
        .navigationTitle(takeId != nil ? "Export take" : "Export")
        .navigationBarBackButtonHidden(true)
        .toolbarTitleDisplayMode(.inline)
        .modifier(HiddenExportNavTitleModifier())
        .task(id: "\(songId):\(takeId ?? "")") {
            store.bind(songId: songId, takeId: takeId)
        }
    }
}

private struct HiddenExportNavTitleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.toolbar(removing: .title)
        } else {
            content
        }
    }
}

private struct ExportBodyContent: View {
    @Environment(\.semanticColors) private var colors

    @Bindable var store: ExportStore

    var body: some View {
        switch store.state {
        case .selecting(let request, let summary):
            ExportSelectingView(
                request: request,
                summary: summary,
                disclosureSeen: store.disclosureSeen,
                onSetMode: { store.setMode($0) },
                onSetFormat: { store.setFormat($0) },
                onSetBundleFormat: { store.setBundleFormat($0) },
                onClearTakeScope: { store.clearTakeScope() },
                onDismissDisclosure: {
                    Task { await store.markDisclosureSeen() }
                },
                onStart: { store.start() }
            )
        case .preparing(let progress, let currentItem):
            ExportPreparingView(
                progress: progress,
                currentItem: currentItem,
                onCancel: { store.cancel() }
            )
        case .success(let bundleName, let byteSize, let mimeType):
            ExportSuccessView(
                bundleName: bundleName,
                byteSize: byteSize,
                mimeType: mimeType,
                exportedFileURL: store.exportedFileURL,
                savedConfirmation: store.savedFileConfirmation,
                onDidSaveToFiles: { message in
                    store.savedFileConfirmation = message
                },
                onReset: { store.reset() }
            )
        case .failure(let error):
            EmptyState(
                systemImage: "arrow.down.circle",
                title: "Export didn't finish",
                body: error.message,
                actionLabel: "Back",
                onAction: { store.reset() }
            )
        case .failureMessage(let message):
            EmptyState(
                systemImage: "arrow.down.circle",
                title: "Export didn't finish",
                body: message,
                actionLabel: "Back",
                onAction: { store.reset() }
            )
        case .cancelled:
            EmptyState(
                systemImage: "arrow.down.circle",
                title: "Export cancelled",
                body: "Nothing was written.",
                actionLabel: "Back",
                onAction: { store.reset() }
            )
        }
    }
}

private struct ExportSelectingView: View {
    @Environment(\.semanticColors) private var colors

    let request: ExportRequest
    let summary: ExportSummary?
    let disclosureSeen: Bool
    let onSetMode: (ExportMode) -> Void
    let onSetFormat: (ExportAudioFormat) -> Void
    let onSetBundleFormat: (BundleContainerFormat) -> Void
    let onClearTakeScope: () -> Void
    let onDismissDisclosure: () -> Void
    let onStart: () -> Void

    private var allLossless: Bool {
        guard let summary else { return false }
        return summary.losslessTakeCount > 0 && !summary.hasLossyTakes
    }

    private var showPackageFormatPicker: Bool {
        summary?.outputMimeType == AudioFormat.mimeSongpadProject || summary?.outputMimeType == "application/zip"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.sm) {
                if request.takeId != nil {
                    SectionHeader("Scope")
                        .padding(.horizontal, Spacing.screen)

                    SettingsGroupCard {
                        HStack(spacing: Spacing.md) {
                            VStack(alignment: .leading, spacing: 4) {
                                TagChip("Single take", tone: .accent)
                                Text(summary?.selectedTakeName ?? "Selected take")
                                    .font(SongPadFonts.titleSmall)
                                    .foregroundStyle(colors.text)
                                Text(
                                    request.mode == .midiOnly
                                        ? "Exports directly as a Standard MIDI (.mid) file"
                                        : "Exports directly as a standalone audio file"
                                )
                                .font(SongPadFonts.bodySmall)
                                .foregroundStyle(colors.textSecondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            SecondaryButton("Full song", compact: true, action: onClearTakeScope)
                        }
                        .padding(.vertical, 10)
                    }

                    if summary?.selectedTakeHasMidi == true {
                        SectionHeader("Take output")
                            .padding(.horizontal, Spacing.screen)
                        HStack(spacing: Spacing.sm) {
                            FilterPill("Audio", selected: request.mode != .midiOnly) {
                                onSetMode(.audioTakes)
                            }
                            FilterPill("MIDI (.mid)", selected: request.mode == .midiOnly) {
                                onSetMode(.midiOnly)
                            }
                        }
                        .padding(.horizontal, Spacing.screen)
                    }
                } else {
                    SectionHeader("What to include")
                        .padding(.horizontal, Spacing.screen)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Spacing.sm) {
                            ForEach([ExportMode.everything, .audioTakes, .lyricsOnly], id: \.self) { mode in
                                FilterPill(modeLabel(mode), selected: request.mode == mode) {
                                    onSetMode(mode)
                                }
                            }
                        }
                        .padding(.horizontal, Spacing.screen)
                    }

                    if showPackageFormatPicker {
                        SectionHeader("Project package")
                            .padding(.horizontal, Spacing.screen)
                        HStack(spacing: Spacing.sm) {
                            FilterPill(
                                "SongPad (.songpad)",
                                selected: request.bundleFormat == .songpad
                            ) {
                                onSetBundleFormat(.songpad)
                            }
                            FilterPill(
                                "Standard (.zip)",
                                selected: request.bundleFormat == .zip
                            ) {
                                onSetBundleFormat(.zip)
                            }
                        }
                        .padding(.horizontal, Spacing.screen)
                    }
                }

                if request.mode != .lyricsOnly && request.mode != .midiOnly {
                    SectionHeader("Audio format")
                        .padding(.horizontal, Spacing.screen)

                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        ForEach(ExportAudioFormat.allCases, id: \.self) { format in
                            FilterPill(
                                format.label(sourceIsLossless: allLossless),
                                selected: request.audioFormat == format
                            ) {
                                onSetFormat(format)
                            }
                        }
                    }
                    .padding(.horizontal, Spacing.screen)

                    if !disclosureSeen {
                        InlineDisclosure(
                            text: "Takes recorded in Standard quality are stored compressed. Exporting them as WAV makes a bigger file, not a better one — only Lossless-mode takes export bit-exact.",
                            onDismiss: onDismissDisclosure
                        )
                        .padding(.horizontal, Spacing.screen)
                        .padding(.top, Spacing.xs)
                    }
                }

                SectionHeader("Summary")
                    .padding(.horizontal, Spacing.screen)

                SettingsGroupCard {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        if let summary {
                            ExportSummaryContent(summary: summary, request: request)
                        } else {
                            Text("Counting…")
                                .font(SongPadFonts.bodyMedium)
                                .foregroundStyle(colors.textSecondary)
                        }
                    }
                    .padding(.vertical, 12)
                }

                PrimaryButton(
                    "Prepare export",
                    enabled: summary != nil,
                    fullWidth: true,
                    action: onStart
                )
                .padding(.horizontal, Spacing.screen)
                .padding(.top, Spacing.lg)
                .padding(.bottom, Spacing.xxxl)
            }
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private func modeLabel(_ mode: ExportMode) -> String {
        switch mode {
        case .everything: return "Everything"
        case .audioTakes: return "Audio takes"
        case .lyricsOnly: return "Lyrics only"
        case .midiOnly: return "MIDI only"
        }
    }
}

private struct ExportSummaryContent: View {
    @Environment(\.semanticColors) private var colors

    let summary: ExportSummary
    let request: ExportRequest

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            if request.mode == .midiOnly {
                Text("\(summary.midiCount) MIDI file\(summary.midiCount == 1 ? "" : "s")")
                    .font(SongPadFonts.bodyLarge)
                    .foregroundStyle(colors.text)
                Text("Standard MIDI (.mid) performance data for DAWs.")
                    .font(SongPadFonts.bodySmall)
                    .foregroundStyle(colors.textSecondary)
            } else if request.mode != .lyricsOnly {
                let takeLine = "\(summary.takeCount) take\(summary.takeCount == 1 ? "" : "s")"
                    + (summary.midiCount > 0 ? " · \(summary.midiCount) MIDI" : "")
                Text(takeLine)
                    .font(SongPadFonts.bodyLarge)
                    .foregroundStyle(colors.text)
                Text(sourceSummaryText)
                    .font(SongPadFonts.bodySmall)
                    .foregroundStyle(colors.textSecondary)
            }

            if request.mode != .audioTakes && request.mode != .midiOnly && request.takeId == nil {
                Text("\(summary.sectionCount) lyric section\(summary.sectionCount == 1 ? "" : "s") · \(summary.noteCount) note\(summary.noteCount == 1 ? "" : "s")")
                    .font(SongPadFonts.bodyLarge)
                    .foregroundStyle(colors.text)
            }

            if !summary.outputFileName.isEmpty {
                Text("Output: \(summary.outputFileName) (\(ExportDisplayFormatting.mimeLabel(summary.outputMimeType)))")
                    .font(SongPadFonts.body(size: 12.5, weight: .medium, relativeTo: .caption))
                    .foregroundStyle(colors.accent)
            }

            Text("About \(ExportDisplayFormatting.byteSizeString(summary.estimatedBytes))")
                .font(SongPadFonts.bodySmall)
                .foregroundStyle(colors.textTertiary)
        }
    }

    private var sourceSummaryText: String {
        if summary.takeCount == 0 {
            return "No audio to include."
        }
        if !summary.hasLossyTakes {
            return "Source: lossless (FLAC) for every take."
        }
        if summary.losslessTakeCount == 0 {
            return "Source: compressed (M4A) for every take."
        }
        return "Source: \(summary.losslessTakeCount) lossless (FLAC), \(summary.takeCount - summary.losslessTakeCount) compressed (M4A)."
    }
}

private struct ExportPreparingView: View {
    @Environment(\.semanticColors) private var colors

    let progress: Float
    let currentItem: String?
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: Spacing.lg) {
            Text("Preparing…")
                .font(SongPadFonts.titleMedium)
                .foregroundStyle(colors.text)

            if let currentItem, !currentItem.isEmpty {
                Text(currentItem)
                    .font(SongPadFonts.bodySmall)
                    .foregroundStyle(colors.textSecondary)
            }

            ProgressView(value: min(max(Double(progress), 0), 1))
                .tint(colors.accent)

            SecondaryButton("Cancel", action: onCancel)
        }
        .padding(Spacing.screen)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct ExportSuccessView: View {
    @Environment(\.semanticColors) private var colors

    let bundleName: String
    let byteSize: Int64
    let mimeType: String
    let exportedFileURL: URL?
    let savedConfirmation: String?
    let onDidSaveToFiles: (String) -> Void
    let onReset: () -> Void

    @State private var isFileExporterPresented = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            SettingsGroupCard {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        TagChip(ExportDisplayFormatting.mimeBadge(mimeType: mimeType, fileName: bundleName), tone: .accent)
                        Text("Ready to export")
                            .font(SongPadFonts.titleLarge)
                            .foregroundStyle(colors.success)
                    }
                    Text("\(bundleName) · \(ExportDisplayFormatting.byteSizeString(byteSize))")
                        .font(SongPadFonts.bodyMedium)
                        .foregroundStyle(colors.textSecondary)

                    if let savedConfirmation, !savedConfirmation.isEmpty {
                        Text(savedConfirmation)
                            .font(SongPadFonts.body(size: 12.5, weight: .semibold, relativeTo: .caption))
                            .foregroundStyle(colors.accent)
                    }
                }
                .padding(.vertical, 14)
            }

            VStack(spacing: Spacing.sm) {
                if let exportedFileURL {
                    PrimaryButton("Save to files", systemImage: "folder", fullWidth: true) {
                        isFileExporterPresented = true
                    }

                    ShareLink(item: exportedFileURL) {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 14, weight: .medium))
                            Text("Send to…")
                                .font(SongPadFonts.heading(size: 14, relativeTo: .callout))
                        }
                        .foregroundStyle(colors.text)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: Dimens.minTouchTarget)
                        .overlay {
                            Capsule().strokeBorder(colors.divider, lineWidth: 1)
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                SecondaryButton("Export again", action: onReset)
            }
            .padding(.horizontal, Spacing.screen)
        }
        .padding(.top, Spacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .fileExporter(
            isPresented: $isFileExporterPresented,
            document: exportedFileURL.map { ExportedFileDocument(fileURL: $0) },
            contentType: ExportDisplayFormatting.utType(for: mimeType, fileName: bundleName),
            defaultFilename: bundleName
        ) { result in
            if case .success = result {
                onDidSaveToFiles("Saved \(bundleName) to Files.")
            }
        }
    }
}

public struct ExportedFileDocument: FileDocument, Sendable {
    public static var readableContentTypes: [UTType] { [.data] }

    private let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public init(configuration: ReadConfiguration) throws {
        throw CocoaError(.fileReadUnsupportedScheme)
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(url: fileURL, options: .immediate)
    }
}

private enum ExportDisplayFormatting {
    static func byteSizeString(_ bytes: Int64) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return "\(bytes / 1024) KB" }
        return String(format: "%.1f MB", Double(bytes) / (1024.0 * 1024.0))
    }

    static func mimeBadge(mimeType: String, fileName: String) -> String {
        let ext = (fileName as NSString).pathExtension.uppercased()
        if !ext.isEmpty && ext.count <= 7 { return ext }
        switch mimeType {
        case "text/plain": return "TXT"
        case AudioFormat.mimeMp3: return "MP3"
        case AudioFormat.mimeWav: return "WAV"
        case AudioFormat.mimeM4a: return "M4A"
        case AudioFormat.mimeFlac: return "FLAC"
        case AudioFormat.mimeMidi: return "MID"
        case AudioFormat.mimeSongpadProject: return "SONGPAD"
        default: return "ZIP"
        }
    }

    static func mimeLabel(_ mimeType: String) -> String {
        switch mimeType {
        case "text/plain": return "Plain text file"
        case AudioFormat.mimeMp3: return "Direct MP3 audio"
        case AudioFormat.mimeWav: return "Direct WAV audio"
        case AudioFormat.mimeM4a: return "Direct M4A audio"
        case AudioFormat.mimeFlac: return "Direct FLAC audio"
        case AudioFormat.mimeMidi: return "Direct Standard MIDI"
        case AudioFormat.mimeSongpadProject: return "SongPad project"
        default: return "ZIP archive"
        }
    }

    static func utType(for mimeType: String, fileName: String) -> UTType {
        let ext = (fileName as NSString).pathExtension.lowercased()
        switch ext {
        case "txt": return .plainText
        case "wav": return .wav
        case "mp3": return .mp3
        case "m4a": return .mpeg4Audio
        case "mid", "midi": return .midi
        case "zip": return .zip
        case "songpad":
            return UTType(exportedAs: "com.songpad.project", conformingTo: .zip)
        default:
            return UTType(mimeType: mimeType) ?? .data
        }
    }
}
