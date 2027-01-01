import SongPadModel
import SongPadUI
import SwiftUI
import UniformTypeIdentifiers

internal struct LibrarySheetRouter: View {
    @Environment(\.semanticColors) private var colors

    @Bindable var store: LibraryStore
    let sheet: LibrarySheet
    let onOpenSong: (String) -> Void
    let onExportSong: (String) -> Void
    let onSetSongReminder: (Song) -> Void

    @State private var showFileImporter = false

    var body: some View {
        Group {
            switch sheet {
            case .sortOptions:
                LibrarySortOptionsSheet(
                    activeOrder: store.state.sortOrder,
                    onSelect: { store.setSortOrder($0) },
                    onDismiss: { store.closeSheet() }
                )

            case .unfiledTakeOptions(let take):
                let isPlaying = store.state.nowPlaying?.take.id == take.id && store.state.nowPlaying?.isPlaying == true
                UnfiledTakeOptionsSheet(
                    take: take,
                    isPlaying: isPlaying,
                    onTogglePlay: {
                        store.togglePlayPause(take)
                        store.closeSheet()
                    },
                    onAddToSong: { Task { await store.openAssignSheet(take) } },
                    onRename: { store.openRenameUnfiledTake(take) },
                    onDuplicate: { Task { await store.duplicateUnfiledTake(take.id) } },
                    onSelectMultiple: { store.enterTakeSelectionMode(initialTakeId: take.id) },
                    onDelete: { store.requestDeleteTake(take) },
                    onDismiss: { store.closeSheet() }
                )

            case .assignTake(let take, let songs):
                AssignTakeSheet(
                    take: take,
                    songs: songs,
                    onCreateNewSong: { store.openNewSongForTake(take) },
                    onAssignToSong: { songId in Task { await store.assignTake(takeId: take.id, songId: songId) } },
                    onDelete: { store.requestDeleteTake(take) },
                    onDismiss: { store.closeSheet() }
                )

            case .newSongForTake(let take):
                LibraryTextInputSheet(
                    title: "New song",
                    fieldLabel: "Song name",
                    initialValue: "",
                    confirmLabel: "Create",
                    onConfirm: { name in
                        Task {
                            if let createdId = await store.createSongForTake(name: name, takeId: take.id) {
                                onOpenSong(createdId)
                            }
                        }
                    },
                    onDismiss: { store.closeSheet() }
                )

            case .renameUnfiledTake(let take):
                LibraryTextInputSheet(
                    title: "Rename take",
                    fieldLabel: "Take name",
                    initialValue: take.name,
                    confirmLabel: "Rename",
                    onConfirm: { name in Task { await store.renameUnfiledTake(takeId: take.id, name: name) } },
                    onDismiss: { store.closeSheet() }
                )

            case .confirmDeleteTake(let take):
                LibraryConfirmSheet(
                    title: "Delete \"\(take.name)\"?",
                    message: "The take is removed from your library. Its file is purged after 7 days.",
                    confirmLabel: "Delete",
                    onConfirm: { Task { await store.deleteTake(takeId: take.id) } },
                    onDismiss: { store.closeSheet() }
                )

            case .confirmDeleteTakes(let takes):
                let count = takes.count
                LibraryConfirmSheet(
                    title: "Delete \(count) take\(count == 1 ? "" : "s")?",
                    message: "Selected takes are removed from your library. Their files are purged after 7 days.",
                    confirmLabel: "Delete \(count)",
                    onConfirm: { Task { await store.confirmDeleteSelectedTakes() } },
                    onDismiss: { store.closeSheet() }
                )

            case .unfiledLyricsOptions(let doc):
                UnfiledLyricsOptionsSheet(
                    document: doc,
                    onEdit: { store.openStandaloneLyrics(documentId: doc.id) },
                    onAddToSong: { Task { await store.openAssignLyricsSheet(doc) } },
                    onRename: { store.openRenameStandaloneLyrics(doc, returnToEditor: false) },
                    onDelete: { store.requestDeleteStandaloneLyrics(doc) },
                    onDismiss: { store.closeSheet() }
                )

            case .assignLyrics(let doc, let songs):
                AssignLyricsSheet(
                    document: doc,
                    songs: songs,
                    onCreateNewSong: { store.openNewSongForLyrics(doc) },
                    onAssignToSong: { songId in Task { await store.assignLyrics(documentId: doc.id, songId: songId) } },
                    onDelete: { store.requestDeleteStandaloneLyrics(doc) },
                    onDismiss: { store.closeSheet() }
                )

            case .newSongForLyrics(let doc):
                LibraryTextInputSheet(
                    title: "New song",
                    fieldLabel: "Song name",
                    initialValue: "",
                    confirmLabel: "Create",
                    onConfirm: { name in
                        Task {
                            if let createdId = await store.createSongForLyrics(name: name, documentId: doc.id) {
                                onOpenSong(createdId)
                            }
                        }
                    },
                    onDismiss: { store.closeSheet() }
                )

            case .editStandaloneLyrics(let documentId):
                StandaloneLyricsEditorSheet(
                    store: store,
                    documentId: documentId,
                    onDismiss: { store.closeSheet() }
                )

            case .renameStandaloneLyrics(let doc, let returnToEditor):
                LibraryTextInputSheet(
                    title: "Rename lyrics",
                    fieldLabel: "Lyrics name",
                    initialValue: doc.name,
                    confirmLabel: "Rename",
                    onConfirm: { name in
                        Task {
                            await store.renameStandaloneLyrics(documentId: doc.id, name: name, returnToEditor: returnToEditor)
                        }
                    },
                    onDismiss: { store.closeSheet() }
                )

            case .confirmDeleteStandaloneLyrics(let doc):
                LibraryConfirmSheet(
                    title: "Delete \"\(doc.name)\"?",
                    message: "These standalone lyrics will be removed from your library.",
                    confirmLabel: "Delete",
                    onConfirm: { Task { await store.deleteStandaloneLyrics(documentId: doc.id) } },
                    onDismiss: { store.closeSheet() }
                )

            case .songOptions(let song):
                SongOptionsSheet(
                    song: song,
                    onRename: { store.openRenameSong(song) },
                    onToggleFavorite: {
                        Task {
                            await store.toggleFavorite(songId: song.id)
                            store.closeSheet()
                        }
                    },
                    onToggleFinished: { Task { await store.toggleFinished(song) } },
                    onToggleArchived: { Task { await store.toggleArchived(song) } },
                    onSetReminder: {
                        store.closeSheet()
                        onSetSongReminder(song)
                    },
                    onExport: {
                        store.closeSheet()
                        onExportSong(song.id)
                    },
                    onDelete: { store.requestDeleteSong(song) },
                    onDismiss: { store.closeSheet() }
                )

            case .renameSong(let song):
                LibraryTextInputSheet(
                    title: "Rename song",
                    fieldLabel: "Song name",
                    initialValue: song.name,
                    confirmLabel: "Rename",
                    onConfirm: { name in Task { await store.renameSong(songId: song.id, name: name) } },
                    onDismiss: { store.closeSheet() }
                )

            case .confirmDeleteSong(let song):
                LibraryConfirmSheet(
                    title: "Delete \"\(song.name)\"?",
                    message: "Takes, lyrics and notes go with it. Files are purged after 7 days.",
                    confirmLabel: "Delete song",
                    onConfirm: { Task { await store.deleteSong(songId: song.id) } },
                    onDismiss: { store.closeSheet() }
                )

            case .importSheet(let importState):
                LibraryImportSheet(
                    state: importState,
                    onPickFile: { showFileImporter = true },
                    onOpenSong: { songId in
                        store.closeSheet()
                        onOpenSong(songId)
                    },
                    onDismiss: { store.closeSheet() }
                )
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.data, .audio, .midi, .plainText, .zip],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task {
                    await store.importFile(url: url)
                }
            }
        }
    }
}

private struct SheetChrome<Content: View>: View {
    @Environment(\.semanticColors) private var colors

    let title: String
    let subtitle: String?
    let onDismiss: () -> Void
    @ViewBuilder let content: Content

    init(
        title: String,
        subtitle: String? = nil,
        onDismiss: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.onDismiss = onDismiss
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(SongPadFonts.heading(size: 19, relativeTo: .title3))
                            .foregroundStyle(colors.text)
                            .accessibilityAddTraits(.isHeader)
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(SongPadFonts.body(size: 12.5, relativeTo: .caption))
                                .foregroundStyle(colors.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(colors.textSecondary)
                            .frame(width: 32, height: 32)
                            .background(colors.surface, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }
                .padding(.bottom, 4)

                content
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, 18)
            .padding(.bottom, 28)
        }
        .background(colors.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Radii.sheet)
    }
}

private struct LibrarySortOptionsSheet: View {
    let activeOrder: LibrarySortOrder
    let onSelect: (LibrarySortOrder) -> Void
    let onDismiss: () -> Void

    var body: some View {
        SheetChrome(
            title: "Sort songs",
            subtitle: "Choose how your library is ordered.",
            onDismiss: onDismiss
        ) {
            SheetOptionGroup {
                ForEach(LibrarySortOrder.allCases) { order in
                    let isSelected = activeOrder == order
                    SheetOptionRow(
                        label: order.label,
                        leadingSystemImage: "arrow.up.arrow.down",
                        meta: isSelected ? "Active" : nil,
                        accent: isSelected,
                        grouped: true,
                        showTopDivider: order != LibrarySortOrder.allCases.first
                    ) {
                        onSelect(order)
                    }
                }
            }
        }
    }
}

private struct UnfiledTakeOptionsSheet: View {
    let take: Take
    let isPlaying: Bool
    let onTogglePlay: () -> Void
    let onAddToSong: () -> Void
    let onRename: () -> Void
    let onDuplicate: () -> Void
    let onSelectMultiple: () -> Void
    let onDelete: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        SheetChrome(
            title: take.name,
            subtitle: "\(take.type.displayLabel) · \(DurationFormat.mmss(take.durationMs)) · \(SongFormatters.relativeTimeLabel(for: take.meta.createdAt))",
            onDismiss: onDismiss
        ) {
            SheetOptionGroup {
                SheetOptionRow(
                    label: isPlaying ? "Pause" : "Play",
                    leadingSystemImage: isPlaying ? "pause.fill" : "play.fill",
                    accent: isPlaying,
                    grouped: true,
                    action: onTogglePlay
                )
                SheetOptionRow(
                    label: "Add to a song…",
                    leadingSystemImage: "text.badge.plus",
                    accent: true,
                    grouped: true,
                    showTopDivider: true,
                    action: onAddToSong
                )
            }

            SheetOptionGroup {
                SheetOptionRow(
                    label: "Rename",
                    leadingSystemImage: "pencil",
                    grouped: true,
                    action: onRename
                )
                SheetOptionRow(
                    label: "Duplicate",
                    leadingSystemImage: "doc.on.doc",
                    grouped: true,
                    showTopDivider: true,
                    action: onDuplicate
                )
                SheetOptionRow(
                    label: "Select multiple…",
                    leadingSystemImage: "checklist",
                    grouped: true,
                    showTopDivider: true,
                    action: onSelectMultiple
                )
            }

            SheetOptionRow(
                label: "Delete take",
                leadingSystemImage: "trash",
                destructive: true,
                action: onDelete
            )
        }
    }
}

private struct AssignTakeSheet: View {
    let take: Take
    let songs: [Song]
    let onCreateNewSong: () -> Void
    let onAssignToSong: (String) -> Void
    let onDelete: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        SheetChrome(
            title: "Add to song",
            subtitle: "\(take.name) · \(DurationFormat.mmss(take.durationMs)) · \(take.type.displayLabel)",
            onDismiss: onDismiss
        ) {
            SheetOptionRow(
                label: "Create a new song from this take",
                leadingSystemImage: "plus",
                accent: true,
                action: onCreateNewSong
            )

            if !songs.isEmpty {
                SheetOptionGroup {
                    ForEach(songs) { song in
                        SheetOptionRow(
                            label: song.name,
                            leadingSystemImage: "music.note",
                            meta: "\(song.takeCount) take\(song.takeCount == 1 ? "" : "s")",
                            grouped: true,
                            showTopDivider: song.id != songs.first?.id
                        ) {
                            onAssignToSong(song.id)
                        }
                    }
                }
            }

            SheetOptionRow(
                label: "Delete take",
                leadingSystemImage: "trash",
                destructive: true,
                action: onDelete
            )
        }
    }
}

private struct UnfiledLyricsOptionsSheet: View {
    let document: LyricsDocument
    let onEdit: () -> Void
    let onAddToSong: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let count = max(1, document.nonEmptySectionCount)
        SheetChrome(
            title: document.name,
            subtitle: "Unfiled lyrics · \(count) section\(count == 1 ? "" : "s")",
            onDismiss: onDismiss
        ) {
            SheetOptionGroup {
                SheetOptionRow(
                    label: "Edit lyrics",
                    leadingSystemImage: "pencil",
                    grouped: true,
                    action: onEdit
                )
                SheetOptionRow(
                    label: "Add to a song…",
                    leadingSystemImage: "text.badge.plus",
                    accent: true,
                    grouped: true,
                    showTopDivider: true,
                    action: onAddToSong
                )
                SheetOptionRow(
                    label: "Rename lyrics",
                    leadingSystemImage: "textformat",
                    grouped: true,
                    showTopDivider: true,
                    action: onRename
                )
            }

            SheetOptionRow(
                label: "Delete lyrics",
                leadingSystemImage: "trash",
                destructive: true,
                action: onDelete
            )
        }
    }
}

private struct AssignLyricsSheet: View {
    let document: LyricsDocument
    let songs: [Song]
    let onCreateNewSong: () -> Void
    let onAssignToSong: (String) -> Void
    let onDelete: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let count = document.nonEmptySectionCount
        SheetChrome(
            title: "Add to song",
            subtitle: "\(document.name) · \(count) section\(count == 1 ? "" : "s")",
            onDismiss: onDismiss
        ) {
            SheetOptionRow(
                label: "Create a new song from these lyrics",
                leadingSystemImage: "plus",
                accent: true,
                action: onCreateNewSong
            )

            if !songs.isEmpty {
                SheetOptionGroup {
                    ForEach(songs) { song in
                        SheetOptionRow(
                            label: song.name,
                            leadingSystemImage: "music.note",
                            meta: "\(song.sectionCount) section\(song.sectionCount == 1 ? "" : "s")",
                            grouped: true,
                            showTopDivider: song.id != songs.first?.id
                        ) {
                            onAssignToSong(song.id)
                        }
                    }
                }
            }

            SheetOptionRow(
                label: "Delete lyrics",
                leadingSystemImage: "trash",
                destructive: true,
                action: onDelete
            )
        }
    }
}

private struct SongOptionsSheet: View {
    let song: Song
    let onRename: () -> Void
    let onToggleFavorite: () -> Void
    let onToggleFinished: () -> Void
    let onToggleArchived: () -> Void
    let onSetReminder: () -> Void
    let onExport: () -> Void
    let onDelete: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let isFinished = song.status == .finished
        let isArchived = song.status == .archived

        SheetChrome(title: song.name, onDismiss: onDismiss) {
            SheetOptionGroup {
                SheetOptionRow(
                    label: "Rename",
                    leadingSystemImage: "pencil",
                    grouped: true,
                    action: onRename
                )
                SheetOptionRow(
                    label: song.isFavorite ? "Remove from favorites" : "Add to favorites",
                    leadingSystemImage: song.isFavorite ? "star.fill" : "star",
                    accent: song.isFavorite,
                    grouped: true,
                    showTopDivider: true,
                    action: onToggleFavorite
                )
                SheetOptionRow(
                    label: isFinished ? "Reopen as Ongoing" : "Mark as Finished",
                    leadingSystemImage: isFinished ? "arrow.counterclockwise" : "checkmark.circle",
                    grouped: true,
                    showTopDivider: true,
                    action: onToggleFinished
                )
                SheetOptionRow(
                    label: SongStatusTransitions.archiveActionLabel(song.status),
                    leadingSystemImage: isArchived ? "tray.and.arrow.up" : "archivebox",
                    grouped: true,
                    showTopDivider: true,
                    action: onToggleArchived
                )
                SheetOptionRow(
                    label: "Set reminder",
                    leadingSystemImage: "bell.badge",
                    grouped: true,
                    showTopDivider: true,
                    action: onSetReminder
                )
                SheetOptionRow(
                    label: "Export & share",
                    leadingSystemImage: "square.and.arrow.up",
                    grouped: true,
                    showTopDivider: true,
                    action: onExport
                )
            }

            SheetOptionRow(
                label: "Delete song",
                leadingSystemImage: "trash",
                destructive: true,
                action: onDelete
            )
        }
    }
}

private struct LibraryTextInputSheet: View {
    @Environment(\.semanticColors) private var colors

    let title: String
    let fieldLabel: String
    let confirmLabel: String
    let onConfirm: (String) -> Void
    let onDismiss: () -> Void

    @State private var text: String
    @FocusState private var isFieldFocused: Bool

    init(
        title: String,
        fieldLabel: String,
        initialValue: String,
        confirmLabel: String,
        onConfirm: @escaping (String) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.title = title
        self.fieldLabel = fieldLabel
        self.confirmLabel = confirmLabel
        self.onConfirm = onConfirm
        self.onDismiss = onDismiss
        self._text = State(initialValue: initialValue)
    }

    private var canSubmit: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        SheetChrome(title: title, onDismiss: onDismiss) {
            SheetOptionGroup {
                VStack(alignment: .leading, spacing: 12) {
                    TextField(fieldLabel, text: $text)
                        .font(SongPadFonts.bodyMedium)
                        .foregroundStyle(colors.text)
                        .tint(colors.accent)
                        .focused($isFieldFocused)
                        .submitLabel(.done)
                        .onSubmit {
                            if canSubmit {
                                onConfirm(text)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(colors.bg, in: RoundedRectangle(cornerRadius: Radii.md, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: Radii.md, style: .continuous)
                                .strokeBorder(colors.divider, lineWidth: 1)
                        }

                    HStack {
                        Spacer()
                        SecondaryButton("Cancel", compact: true, action: onDismiss)
                        PrimaryButton(confirmLabel, compact: true, enabled: canSubmit) {
                            onConfirm(text)
                        }
                    }
                }
                .padding(.vertical, 12)
            }
        }
        .onAppear {
            isFieldFocused = true
        }
    }
}

private struct LibraryConfirmSheet: View {
    @Environment(\.semanticColors) private var colors

    let title: String
    let message: String
    let confirmLabel: String
    let onConfirm: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        SheetChrome(title: title, subtitle: message, onDismiss: onDismiss) {
            HStack(spacing: Spacing.sm) {
                SecondaryButton("Cancel", action: onDismiss)
                Spacer()
                Button(action: onConfirm) {
                    Text(confirmLabel)
                        .font(SongPadFonts.heading(size: 14, relativeTo: .callout))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .frame(minHeight: Dimens.minTouchTarget)
                        .background(colors.destructive, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.top, Spacing.sm)
        }
    }
}

private struct LibraryImportSheet: View {
    @Environment(\.semanticColors) private var colors

    let state: LibraryImportSheetState
    let onPickFile: () -> Void
    let onOpenSong: (String) -> Void
    let onDismiss: () -> Void

    var body: some View {
        SheetChrome(
            title: "Import to SongPad",
            subtitle: "Restore exported songs (.songpad, .zip), or bring in audio, MIDI, and .txt lyrics.",
            onDismiss: onDismiss
        ) {
            if state.isBusy {
                SheetOptionGroup {
                    HStack(spacing: 12) {
                        ProgressView()
                            .tint(colors.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(state.statusTitle ?? "Importing…")
                                .font(SongPadFonts.body(size: 14, weight: .semibold, relativeTo: .subheadline))
                                .foregroundStyle(colors.text)
                            if let body = state.statusBody {
                                Text(body)
                                    .font(SongPadFonts.bodySmall)
                                    .foregroundStyle(colors.textSecondary)
                            }
                        }
                    }
                    .padding(.vertical, 12)
                }
            } else if let title = state.statusTitle {
                SheetOptionGroup {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title)
                            .font(SongPadFonts.body(size: 14.5, weight: .semibold, relativeTo: .subheadline))
                            .foregroundStyle(state.isError ? colors.destructive : colors.text)
                        if let body = state.statusBody {
                            Text(body)
                                .font(SongPadFonts.bodySmall)
                                .foregroundStyle(colors.textSecondary)
                        }
                        if let importedSongId = state.importedSongId {
                            HStack {
                                Spacer()
                                PrimaryButton("Open imported song", compact: true) {
                                    onOpenSong(importedSongId)
                                }
                            }
                            .padding(.top, 6)
                        }
                    }
                    .padding(.vertical, 12)
                }
            }

            SheetOptionRow(
                label: "Choose file…",
                leadingSystemImage: "doc",
                accent: true,
                action: onPickFile
            )
        }
    }
}

private struct StandaloneLyricsEditorSheet: View {
    @Environment(\.semanticColors) private var colors

    @Bindable var store: LibraryStore
    let documentId: String
    let onDismiss: () -> Void

    @State private var document: LyricsDocument?
    @State private var retaggingSection: Section?

    var body: some View {
        SheetChrome(
            title: document?.name ?? "Lyrics",
            subtitle: document.map {
                let count = $0.nonEmptySectionCount
                return "Unfiled lyrics · \(count) section\(count == 1 ? "" : "s")"
            },
            onDismiss: onDismiss
        ) {
            if let doc = document {
                let sorted = doc.sections.sorted { $0.sortOrder < $1.sortOrder }
                ForEach(sorted) { section in
                    StandaloneSectionCard(
                        section: section,
                        canDelete: sorted.count > 1,
                        onEditText: { newText in
                            store.editStandaloneSection(sectionId: section.id, text: newText)
                        },
                        onRetag: {
                            retaggingSection = section
                        },
                        onDelete: {
                            Task { await store.deleteStandaloneSection(sectionId: section.id) }
                        }
                    )
                }

                HStack {
                    SecondaryButton("+ Section", compact: true) {
                        Task { await store.insertStandaloneSection(documentId: doc.id) }
                    }
                    Spacer()
                    PrimaryButton("Add to a song", compact: true) {
                        Task { await store.openAssignLyricsSheet(doc) }
                    }
                }
                .padding(.top, 4)

                SheetOptionRow(label: "Rename lyrics", leadingSystemImage: "pencil") {
                    store.openRenameStandaloneLyrics(doc, returnToEditor: true)
                }
                SheetOptionRow(label: "Delete lyrics", leadingSystemImage: "trash", destructive: true) {
                    store.requestDeleteStandaloneLyrics(doc)
                }
            } else {
                ProgressView()
                    .tint(colors.accent)
            }
        }
        .task(id: documentId) {
            for await current in store.observeStandaloneLyrics(documentId: documentId) {
                guard !Task.isCancelled else { break }
                if document != current {
                    document = current
                }
            }
        }
        .onDisappear {
            store.flushStandaloneLyricsEdits()
        }
        .sheet(item: $retaggingSection) { section in
            SectionTagPickerSheet(
                title: "Section tag",
                activeTag: section.tag,
                onSelectTag: { tag, custom in
                    Task {
                        await store.retagStandaloneSection(sectionId: section.id, tag: tag, customLabel: custom)
                    }
                    retaggingSection = nil
                },
                onDismiss: { retaggingSection = nil }
            )
        }
    }
}

private struct StandaloneSectionCard: View {
    @Environment(\.semanticColors) private var colors

    let section: Section
    let canDelete: Bool
    let onEditText: (String) -> Void
    let onRetag: () -> Void
    let onDelete: () -> Void

    @State private var draftText: String
    @FocusState private var isFocused: Bool

    init(
        section: Section,
        canDelete: Bool,
        onEditText: @escaping (String) -> Void,
        onRetag: @escaping () -> Void,
        onDelete: @escaping () -> Void
    ) {
        self.section = section
        self.canDelete = canDelete
        self.onEditText = onEditText
        self.onRetag = onRetag
        self.onDelete = onDelete
        self._draftText = State(initialValue: section.bodyText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TagChip(section.displayLabel, tone: .accent, action: onRetag)
                Spacer()
                if canDelete {
                    Button(action: onDelete) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(colors.textTertiary)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Delete \(section.displayLabel)")
                }
            }

            TextField("Write lyrics…", text: $draftText, axis: .vertical)
                .font(SongPadFonts.bodyMedium)
                .foregroundStyle(colors.text)
                .tint(colors.accent)
                .lineLimit(2...10)
                .focused($isFocused)
                .onChange(of: draftText) { _, newValue in
                    if newValue != section.bodyText {
                        onEditText(newValue)
                    }
                }
                .onChange(of: section.bodyText) { _, external in
                    if !isFocused && draftText != external {
                        draftText = external
                    }
                }
        }
        .padding(12)
        .background(colors.bg, in: RoundedRectangle(cornerRadius: Radii.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radii.md, style: .continuous)
                .strokeBorder(isFocused ? colors.accent : colors.divider, lineWidth: isFocused ? 1.5 : 1)
        }
    }
}
