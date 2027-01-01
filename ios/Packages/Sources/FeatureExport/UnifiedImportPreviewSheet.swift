@preconcurrency import AVFoundation
import SongPadModel
import SongPadUI
import SwiftUI

/// Unified Import Preview Sheet showing staged items from Share Extension, Open With,
/// or file picker with audio preview, duplicate warnings, destination selection, and commit.
public struct UnifiedImportPreviewSheet: View {
    @Environment(\.semanticColors) private var colors
    @Environment(\.dismiss) private var dismiss

    @Bindable private var store: ImportStore
    private let customSongs: [Song]?
    private let onOpenCompletedSong: (String) -> Void

    @State private var previewPlayer = StagedAudioPreviewPlayer()

    public init(
        store: ImportStore,
        songs: [Song]? = nil,
        onOpenCompletedSong: @escaping (String) -> Void
    ) {
        self.store = store
        self.customSongs = songs
        self.onOpenCompletedSong = onOpenCompletedSong
    }

    private var resolvedSongs: [Song] {
        customSongs ?? store.availableSongs
    }

    private var sheetTitle: String {
        let state = store.state
        if state.isStaging { return "Inspecting files…" }
        if state.isImporting { return "Importing…" }
        if state.completionTitle != nil {
            return state.isError ? "Import issue" : "Import complete"
        }
        if state.stagedItems.count > 1 {
            return "Import \(state.stagedItems.count) files"
        }
        return "Import into SongPad"
    }

    private var showSubtitle: Bool {
        let state = store.state
        return !state.isStaging
            && !state.isImporting
            && state.completionTitle == nil
            && !state.stagedItems.isEmpty
    }

    public var body: some View {
        let state = store.state
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {
                ImportSheetHeader(
                    title: sheetTitle,
                    subtitle: showSubtitle ? "Review detected files and choose where to place them." : nil,
                    onClose: {
                        previewPlayer.stop()
                        store.dismiss()
                        dismiss()
                    }
                )

                if state.isStaging || state.isImporting {
                    ImportProgressSection(isStaging: state.isStaging)
                } else if let completionTitle = state.completionTitle {
                    ImportCompletionSection(
                        title: completionTitle,
                        bodyText: state.completionBody,
                        completedSongId: state.completedSongId,
                        isError: state.isError,
                        onOpenSong: { songId in
                            previewPlayer.stop()
                            store.dismiss()
                            dismiss()
                            onOpenCompletedSong(songId)
                        },
                        onDone: {
                            previewPlayer.stop()
                            store.dismiss()
                            dismiss()
                        }
                    )
                } else {
                    if !state.stageErrors.isEmpty {
                        ImportErrorsBanner(errors: state.stageErrors)
                    }

                    ForEach(state.stagedItems) { item in
                        StagedImportItemCard(
                            item: item,
                            isPlaying: previewPlayer.playingItemId == item.id,
                            canRemove: state.stagedItems.count > 1,
                            onTogglePlay: {
                                previewPlayer.toggle(item: item)
                            },
                            onRemove: {
                                if previewPlayer.playingItemId == item.id {
                                    previewPlayer.stop()
                                }
                                store.removeStagedItem(item.id)
                            }
                        )
                    }

                    if !state.stagedItems.isEmpty && state.hasNonBundleItems {
                        ImportDestinationSection(
                            store: store,
                            songs: resolvedSongs
                        )
                    }

                    if !state.stagedItems.isEmpty {
                        let canCommit = state.destinationMode != .existingSong || state.selectedSongId != nil
                        PrimaryButton(
                            commitButtonLabel(for: state.stagedItems),
                            enabled: canCommit,
                            fullWidth: true
                        ) {
                            previewPlayer.stop()
                            Task { await store.commitStagedImports() }
                        }
                        .padding(.top, Spacing.xs)
                    }

                    SecondaryButton("Cancel") {
                        previewPlayer.stop()
                        store.dismiss()
                        dismiss()
                    }
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, 16)
            .padding(.bottom, 28)
        }
        .background(colors.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Radii.sheet)
        .onDisappear {
            previewPlayer.stop()
        }
    }

    private func commitButtonLabel(for items: [StagedImportItem]) -> String {
        if items.count > 1 {
            return "Import \(items.count) files"
        }
        guard let single = items.first else { return "Import" }
        switch single.kind {
        case .songBundle: return "Import song project"
        case .midi: return "Import MIDI take"
        case .audio: return "Import audio take"
        case .lyrics: return "Import lyrics"
        }
    }
}

private struct ImportSheetHeader: View {
    @Environment(\.semanticColors) private var colors

    let title: String
    let subtitle: String?
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(SongPadFonts.heading(size: 19, relativeTo: .title3))
                    .foregroundStyle(colors.text)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                IconAction(systemImage: "xmark", accessibilityLabel: "Close", action: onClose)
            }

            if let subtitle {
                Text(subtitle)
                    .font(SongPadFonts.bodySmall)
                    .foregroundStyle(colors.textSecondary)
            }
        }
    }
}

private struct ImportProgressSection: View {
    @Environment(\.semanticColors) private var colors

    let isStaging: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            ProgressView()
                .progressViewStyle(.linear)
                .tint(colors.accent)
            Text(
                isStaging
                    ? "Reading metadata and checking for duplicates…"
                    : "Copying files into SongPad library and building waveforms…"
            )
            .font(SongPadFonts.bodySmall)
            .foregroundStyle(colors.textSecondary)
        }
        .padding(.vertical, Spacing.sm)
    }
}

private struct ImportCompletionSection: View {
    @Environment(\.semanticColors) private var colors

    let title: String
    let bodyText: String?
    let completedSongId: String?
    let isError: Bool
    let onOpenSong: (String) -> Void
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(SongPadFonts.titleSmall)
                    .foregroundStyle(isError ? colors.accent800 : colors.success)

                if let bodyText, !bodyText.isEmpty {
                    Text(bodyText)
                        .font(SongPadFonts.bodySmall)
                        .foregroundStyle(isError ? colors.accent800 : colors.textSecondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isError ? colors.accent100 : colors.surface, in: RoundedRectangle(cornerRadius: Radii.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radii.card, style: .continuous)
                    .strokeBorder(isError ? colors.accent : colors.divider, lineWidth: 1)
            }

            if let completedSongId {
                PrimaryButton("Open song", fullWidth: true) {
                    onOpenSong(completedSongId)
                }
            }

            SecondaryButton("Done", action: onDone)
        }
    }
}

private struct ImportErrorsBanner: View {
    @Environment(\.semanticColors) private var colors

    private struct ImportErrorItem: Identifiable {
        let id: String
        let message: String
    }

    private let items: [ImportErrorItem]

    init(errors: [String]) {
        self.items = zip(errors.indices, errors).map { index, message in
            ImportErrorItem(id: "\(index)-\(message)", message: message)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(items) { item in
                Text(item.message)
                    .font(SongPadFonts.bodySmall)
                    .foregroundStyle(colors.accent800)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.accent100, in: RoundedRectangle(cornerRadius: Radii.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radii.card, style: .continuous)
                .strokeBorder(colors.accent, lineWidth: 1)
        }
    }
}

private struct StagedImportItemCard: View {
    @Environment(\.semanticColors) private var colors

    let item: StagedImportItem
    let isPlaying: Bool
    let canRemove: Bool
    let onTogglePlay: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if item.kind == .audio {
                    Button(action: onTogglePlay) {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(isPlaying ? colors.onAccent : colors.accent800)
                            .frame(width: 38, height: 38)
                            .background(isPlaying ? colors.accent : colors.accent100, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isPlaying ? "Pause preview" : "Preview audio")
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        TagChip(kindBadge, tone: .accent)
                        Text(item.bundleSongName ?? item.suggestedTitle)
                            .font(SongPadFonts.titleSmall)
                            .foregroundStyle(colors.text)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    Text(metadataLine)
                        .font(SongPadFonts.bodySmall)
                        .foregroundStyle(colors.textSecondary)
                        .lineLimit(2)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if canRemove {
                    Button(action: onRemove) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(colors.textTertiary)
                            .frame(width: 32, height: 32)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(item.displayName)")
                }
            }

            if let warning = item.duplicateWarning, !warning.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(colors.accent)
                        .accessibilityHidden(true)
                    Text(warning)
                        .font(SongPadFonts.bodySmall)
                        .foregroundStyle(colors.accent800)
                }
            }
        }
        .padding(14)
        .background(colors.surface, in: RoundedRectangle(cornerRadius: Radii.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radii.card, style: .continuous)
                .strokeBorder(colors.divider, lineWidth: 1)
        }
    }

    private var kindBadge: String {
        switch item.kind {
        case .songBundle: return "SONGPAD"
        case .audio: return "AUDIO"
        case .midi: return "MIDI"
        case .lyrics: return "LYRICS"
        }
    }

    private var metadataLine: String {
        switch item.kind {
        case .songBundle:
            var parts: [String] = []
            if item.bundleTakeCount > 0 {
                parts.append("\(item.bundleTakeCount) take\(item.bundleTakeCount == 1 ? "" : "s")")
            }
            if item.bundleSectionCount > 0 {
                parts.append("\(item.bundleSectionCount) section\(item.bundleSectionCount == 1 ? "" : "s")")
            }
            if item.bundleNoteCount > 0 {
                parts.append("\(item.bundleNoteCount) note\(item.bundleNoteCount == 1 ? "" : "s")")
            }
            parts.append(formatBytes(item.byteSize))
            return parts.joined(separator: " · ")

        case .audio:
            return "\(DurationFormat.mmss(item.durationMs)) · \(formatBytes(item.byteSize)) · \(item.displayName)"

        case .midi:
            return "\(item.midiNoteCount) note\(item.midiNoteCount == 1 ? "" : "s") · \(DurationFormat.mmss(item.durationMs)) · \(formatBytes(item.byteSize))"

        case .lyrics:
            if let snippet = item.lyricsPreviewSnippet, !snippet.isEmpty {
                return snippet
            }
            return "\(item.bundleSectionCount) section\(item.bundleSectionCount == 1 ? "" : "s") · \(formatBytes(item.byteSize))"
        }
    }

    private func formatBytes(_ bytes: Int64) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return "\(bytes / 1024) KB" }
        return String(format: "%.1f MB", Double(bytes) / (1024.0 * 1024.0))
    }
}

private struct ImportDestinationSection: View {
    @Environment(\.semanticColors) private var colors

    @Bindable var store: ImportStore
    let songs: [Song]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text("Destination")
                .font(SongPadFonts.labelLarge)
                .foregroundStyle(colors.text)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.sm) {
                    FilterPill("Unfiled", selected: store.state.destinationMode == .unfiled) {
                        store.setDestinationMode(.unfiled)
                    }
                    FilterPill("New song", selected: store.state.destinationMode == .newSong) {
                        store.setDestinationMode(.newSong)
                    }
                    if !songs.isEmpty {
                        FilterPill("Existing song", selected: store.state.destinationMode == .existingSong) {
                            store.setDestinationMode(.existingSong)
                        }
                    }
                }
            }

            switch store.state.destinationMode {
            case .unfiled:
                Text("Saves to your Library so you can organize it into a song later.")
                    .font(SongPadFonts.bodySmall)
                    .foregroundStyle(colors.textSecondary)

            case .newSong:
                TextField("New song title", text: $store.state.newSongName)
                    .font(SongPadFonts.bodyMedium)
                    .foregroundStyle(colors.text)
                    .tint(colors.accent)
                    .textInputAutocapitalization(.words)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(colors.surface, in: RoundedRectangle(cornerRadius: Radii.md, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Radii.md, style: .continuous)
                            .strokeBorder(colors.divider, lineWidth: 1)
                    }

            case .existingSong:
                SheetOptionGroup {
                    let visibleSongs = Array(songs.prefix(8))
                    ForEach(visibleSongs) { song in
                        let selected = store.state.selectedSongId == song.id
                        SheetOptionRow(
                            label: song.name,
                            accent: selected,
                            grouped: true,
                            showTopDivider: song.id != visibleSongs.first?.id,
                            trailing: {
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(colors.accent)
                                }
                            }
                        ) {
                            store.setSelectedSongId(song.id)
                        }
                    }
                }
            }
        }
    }
}

@MainActor
@Observable
private final class StagedAudioPreviewPlayer: NSObject, AVAudioPlayerDelegate {
    private(set) var playingItemId: String?
    private var player: AVAudioPlayer?

    func toggle(item: StagedImportItem) {
        if playingItemId == item.id {
            stop()
            return
        }
        stop()
        let url = URL(fileURLWithPath: item.stagedPath)
        guard let nextPlayer = try? AVAudioPlayer(contentsOf: url) else {
            stop()
            return
        }
        nextPlayer.delegate = self
        if nextPlayer.prepareToPlay() && nextPlayer.play() {
            player = nextPlayer
            playingItemId = item.id
        } else {
            stop()
        }
    }

    func stop() {
        player?.stop()
        player = nil
        playingItemId = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.stop()
        }
    }
}
