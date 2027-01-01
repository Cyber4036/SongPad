import SongPadModel
import SongPadUI
import SwiftUI
import UniformTypeIdentifiers

internal struct SongDetailSheetRouter: View {
    @Bindable var store: SongDetailStore
    let dialog: SongDetailDialog
    let songState: SongDetailState
    let onExport: (String) -> Void
    let onExportTake: (_ songId: String, _ takeId: String) -> Void
    let onNavigateToRef: (SongDetailTab, String) -> Void

    @State private var showFileImporter = false

    var body: some View {
        Group {
            switch dialog {
            case .songOptions:
                if case .loaded(let song, _, _, _, _, _, _, _, _, let activeSongReminder, _) = songState {
                    SongDetailOptionsSheet(
                        song: song,
                        activeReminderLabel: activeSongReminder?.preset?.label ?? (activeSongReminder != nil ? "Set" : nil),
                        onRename: { store.showDialog(.renameSong) },
                        onToggleFavorite: {
                            Task {
                                await store.toggleFavorite()
                                store.closeDialog()
                            }
                        },
                        onToggleFinished: {
                            Task {
                                await store.toggleFinished()
                                store.closeDialog()
                            }
                        },
                        onToggleArchived: {
                            Task {
                                await store.toggleArchived()
                                store.closeDialog()
                            }
                        },
                        onSetReminder: { store.showDialog(.setReminder(targetTake: nil)) },
                        onImport: { store.openImportDialog() },
                        onExport: {
                            store.closeDialog()
                            onExport(song.id)
                        },
                        onDelete: { store.showDialog(.confirmDeleteSong) },
                        onDismiss: { store.closeDialog() }
                    )
                }

            case .setReminder(let targetTake):
                if case .loaded(let song, _, _, _, _, _, _, _, _, let activeSongReminder, let activeTakeReminders) = songState {
                    let active = targetTake.flatMap { activeTakeReminders[$0.id] } ?? activeSongReminder
                    SetReminderSheet(
                        targetTitle: targetTake?.name ?? song.name,
                        activePreset: active?.preset,
                        hasActiveReminder: active != nil,
                        onSelectPreset: { preset in
                            Task { await store.setReminder(preset: preset, targetTake: targetTake) }
                        },
                        onClear: {
                            Task { await store.clearReminder(targetTake: targetTake) }
                        },
                        onDismiss: { store.closeDialog() }
                    )
                }

            case .renameSong:
                if case .loaded(let song, _, _, _, _, _, _, _, _, _, _) = songState {
                    DetailTextInputSheet(
                        title: "Rename song",
                        fieldLabel: "Song name",
                        initialValue: song.name,
                        confirmLabel: "Rename",
                        onConfirm: { name in Task { await store.renameSong(name) } },
                        onDismiss: { store.closeDialog() }
                    )
                }

            case .takeOptions(let take):
                if case .loaded(let song, _, _, _, _, _, let nowPlaying, _, _, _, let activeTakeReminders) = songState {
                    let isPlaying = nowPlaying?.take.id == take.id && nowPlaying?.isPlaying == true
                    let takeReminder = activeTakeReminders[take.id]
                    let reminderLabel = takeReminder?.preset?.label ?? (takeReminder != nil ? "Set" : nil)

                    TakeOptionsSheet(
                        take: take,
                        isPlaying: isPlaying,
                        reminderLabel: reminderLabel,
                        onTogglePlay: {
                            store.togglePlayPause(take)
                            store.closeDialog()
                        },
                        onRename: { store.showDialog(.renameTake(take)) },
                        onSetReminder: { store.showDialog(.setReminder(targetTake: take)) },
                        onDuplicate: { Task { await store.duplicateTake(takeId: take.id) } },
                        onExportTake: {
                            store.closeDialog()
                            onExportTake(song.id, take.id)
                        },
                        onMoveToSong: { Task { await store.openMoveTakeDialog(take) } },
                        onSelectMultiple: { store.enterTakeSelectionMode(initialTakeId: take.id) },
                        onDelete: { store.showDialog(.confirmDeleteTake(take)) },
                        onDismiss: { store.closeDialog() }
                    )
                }

            case .renameTake(let take):
                DetailTextInputSheet(
                    title: "Rename take",
                    fieldLabel: "Take name",
                    initialValue: take.name,
                    confirmLabel: "Rename",
                    onConfirm: { name in Task { await store.renameTake(takeId: take.id, name: name) } },
                    onDismiss: { store.closeDialog() }
                )

            case .moveTake(let take, let songs):
                MoveTakeSheet(
                    take: take,
                    songs: songs,
                    onMove: { targetSongId in Task { await store.moveTake(takeId: take.id, targetSongId: targetSongId) } },
                    onDismiss: { store.closeDialog() }
                )

            case .sectionOptions(let section):
                SectionOptionsSheet(
                    section: section,
                    onEditInLyrics: {
                        store.closeDialog()
                        onNavigateToRef(.lyrics, section.id)
                    },
                    onRetag: { store.showDialog(.retagSection(section)) },
                    onDelete: {
                        store.showDialog(.confirmDeleteSection(sectionId: section.id, label: section.displayLabel))
                    },
                    onDismiss: { store.closeDialog() }
                )

            case .retagSection(let section):
                SectionTagPickerSheet(
                    title: "Section tag",
                    activeTag: section.tag,
                    onSelectTag: { tag, custom in
                        Task { await store.retagSection(sectionId: section.id, tag: tag, customLabel: custom) }
                    },
                    onDismiss: { store.closeDialog() }
                )

            case .noteOptions(let note):
                if case .loaded(_, _, _, let takesState, _, _, let nowPlaying, _, _, _, _) = songState {
                    let voiceTake = note.voiceTakeId.flatMap { vid in
                        takesState.takesOrEmpty.first(where: { $0.id == vid })
                    }
                    let isPlayingVoice = voiceTake != nil && nowPlaying?.take.id == voiceTake?.id && nowPlaying?.isPlaying == true
                    NoteOptionsSheet(
                        note: note,
                        voiceTake: voiceTake,
                        isPlayingVoice: isPlayingVoice,
                        onToggleVoicePlay: { take in
                            store.togglePlayPause(take)
                            store.closeDialog()
                        },
                        onViewInNotes: {
                            store.closeDialog()
                            onNavigateToRef(.notes, note.id)
                        },
                        onEdit: {
                            store.closeDialog()
                            store.selectTab(.notes)
                            store.composeNote(note.bodyText, editingNoteId: note.id)
                        },
                        onDelete: { store.showDialog(.confirmDeleteNote(noteId: note.id)) },
                        onDismiss: { store.closeDialog() }
                    )
                }

            case .confirmDeleteTake(let take):
                DetailConfirmSheet(
                    title: "Delete \"\(take.name)\"?",
                    message: "The take is removed from this song. Its file is purged after 7 days.",
                    confirmLabel: "Delete",
                    onConfirm: { Task { await store.deleteTake(takeId: take.id) } },
                    onDismiss: { store.closeDialog() }
                )

            case .confirmDeleteTakes(let takes):
                let count = takes.count
                DetailConfirmSheet(
                    title: "Delete \(count) take\(count == 1 ? "" : "s")?",
                    message: "Selected takes are removed from this song. Their files are purged after 7 days.",
                    confirmLabel: "Delete \(count)",
                    onConfirm: { Task { await store.confirmDeleteSelectedTakes() } },
                    onDismiss: { store.closeDialog() }
                )

            case .confirmDeleteSection(let sectionId, let label):
                DetailConfirmSheet(
                    title: "Delete \(label)?",
                    message: "Its lyrics are removed. This can't be undone.",
                    confirmLabel: "Delete",
                    onConfirm: { Task { await store.deleteSection(sectionId: sectionId) } },
                    onDismiss: { store.closeDialog() }
                )

            case .confirmDeleteNote(let noteId):
                DetailConfirmSheet(
                    title: "Delete note?",
                    message: "This can't be undone.",
                    confirmLabel: "Delete",
                    onConfirm: { Task { await store.deleteNote(noteId: noteId) } },
                    onDismiss: { store.closeDialog() }
                )

            case .confirmDeleteSong:
                DetailConfirmSheet(
                    title: "Delete this song?",
                    message: "Takes, lyrics and notes go with it. Files are purged after 7 days.",
                    confirmLabel: "Delete song",
                    onConfirm: { Task { await store.deleteSong() } },
                    onDismiss: { store.closeDialog() }
                )

            case .importSheet(let importState):
                SongDetailImportSheet(
                    state: importState,
                    onPickFile: { showFileImporter = true },
                    onDismiss: { store.closeDialog() }
                )
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.audio, .midi, .plainText, .data],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task {
                    await store.importIntoSong(url: url)
                }
            }
        }
    }
}

private struct DetailSheetChrome<Content: View>: View {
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

private struct SongDetailOptionsSheet: View {
    let song: Song
    let activeReminderLabel: String?
    let onRename: () -> Void
    let onToggleFavorite: () -> Void
    let onToggleFinished: () -> Void
    let onToggleArchived: () -> Void
    let onSetReminder: () -> Void
    let onImport: () -> Void
    let onExport: () -> Void
    let onDelete: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let isFinished = song.status == .finished
        let isArchived = song.status == .archived
        let subtitle = [
            isFinished ? "Finished" : nil,
            isArchived ? "Archived" : nil,
            activeReminderLabel.map { "Reminder: \($0)" },
        ].compactMap { $0 }.joined(separator: " · ")

        DetailSheetChrome(title: song.name, subtitle: subtitle.isEmpty ? nil : subtitle, onDismiss: onDismiss) {
            SheetOptionGroup {
                SheetOptionRow(label: "Rename", leadingSystemImage: "pencil", grouped: true, action: onRename)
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
                    label: isArchived ? "Unarchive" : "Archive",
                    leadingSystemImage: isArchived ? "tray.and.arrow.up" : "archivebox",
                    grouped: true,
                    showTopDivider: true,
                    action: onToggleArchived
                )
                SheetOptionRow(
                    label: "Set reminder",
                    leadingSystemImage: "bell.badge",
                    meta: activeReminderLabel,
                    grouped: true,
                    showTopDivider: true,
                    action: onSetReminder
                )
            }

            SheetOptionGroup {
                SheetOptionRow(
                    label: "Import into song",
                    leadingSystemImage: "doc.badge.plus",
                    grouped: true,
                    action: onImport
                )
                SheetOptionRow(
                    label: "Export & share",
                    leadingSystemImage: "square.and.arrow.up",
                    grouped: true,
                    showTopDivider: true,
                    action: onExport
                )
            }

            SheetOptionRow(label: "Delete song", leadingSystemImage: "trash", destructive: true, action: onDelete)
        }
    }
}

private struct SetReminderSheet: View {
    let targetTitle: String
    let activePreset: ReminderPreset?
    let hasActiveReminder: Bool
    let onSelectPreset: (ReminderPreset) -> Void
    let onClear: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        DetailSheetChrome(title: "Set reminder", subtitle: targetTitle, onDismiss: onDismiss) {
            SheetOptionGroup {
                ForEach(ReminderPreset.allCases, id: \.self) { preset in
                    SheetOptionRow(
                        label: preset.label,
                        leadingSystemImage: "clock",
                        accent: activePreset == preset,
                        grouped: true,
                        showTopDivider: preset != ReminderPreset.allCases.first
                    ) {
                        onSelectPreset(preset)
                    }
                }
            }

            if hasActiveReminder {
                SheetOptionRow(
                    label: "Clear reminder",
                    leadingSystemImage: "bell.slash",
                    destructive: true,
                    action: onClear
                )
            }
        }
    }
}

private struct TakeOptionsSheet: View {
    let take: Take
    let isPlaying: Bool
    let reminderLabel: String?
    let onTogglePlay: () -> Void
    let onRename: () -> Void
    let onSetReminder: () -> Void
    let onDuplicate: () -> Void
    let onExportTake: () -> Void
    let onMoveToSong: () -> Void
    let onSelectMultiple: () -> Void
    let onDelete: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        DetailSheetChrome(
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
                    label: "Rename",
                    leadingSystemImage: "pencil",
                    grouped: true,
                    showTopDivider: true,
                    action: onRename
                )
                SheetOptionRow(
                    label: "Set reminder",
                    leadingSystemImage: "bell.badge",
                    meta: reminderLabel,
                    grouped: true,
                    showTopDivider: true,
                    action: onSetReminder
                )
                SheetOptionRow(
                    label: "Duplicate",
                    leadingSystemImage: "doc.on.doc",
                    grouped: true,
                    showTopDivider: true,
                    action: onDuplicate
                )
            }

            SheetOptionGroup {
                SheetOptionRow(
                    label: "Export take",
                    leadingSystemImage: "square.and.arrow.up",
                    grouped: true,
                    action: onExportTake
                )
                SheetOptionRow(
                    label: "Move to another song…",
                    leadingSystemImage: "folder",
                    grouped: true,
                    showTopDivider: true,
                    action: onMoveToSong
                )
                SheetOptionRow(
                    label: "Select multiple…",
                    leadingSystemImage: "checklist",
                    grouped: true,
                    showTopDivider: true,
                    action: onSelectMultiple
                )
            }

            SheetOptionRow(label: "Delete take", leadingSystemImage: "trash", destructive: true, action: onDelete)
        }
    }
}

private struct MoveTakeSheet: View {
    @Environment(\.semanticColors) private var colors

    let take: Take
    let songs: [Song]
    let onMove: (String) -> Void
    let onDismiss: () -> Void

    var body: some View {
        DetailSheetChrome(title: "Move \"\(take.name)\" to…", onDismiss: onDismiss) {
            if songs.isEmpty {
                Text("No other songs available.")
                    .font(SongPadFonts.bodyMedium)
                    .foregroundStyle(colors.textSecondary)
                    .padding(Spacing.lg)
            } else {
                SheetOptionGroup {
                    ForEach(songs) { song in
                        SheetOptionRow(
                            label: song.name,
                            leadingSystemImage: "music.note",
                            meta: "\(song.takeCount) take\(song.takeCount == 1 ? "" : "s")",
                            grouped: true,
                            showTopDivider: song.id != songs.first?.id
                        ) {
                            onMove(song.id)
                        }
                    }
                }
            }
        }
    }
}

private struct SectionOptionsSheet: View {
    let section: Section
    let onEditInLyrics: () -> Void
    let onRetag: () -> Void
    let onDelete: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let firstLine = section.bodyText
            .components(separatedBy: .newlines)
            .first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            ?? "Empty lyric section"

        DetailSheetChrome(title: section.displayLabel, subtitle: firstLine, onDismiss: onDismiss) {
            SheetOptionGroup {
                SheetOptionRow(label: "Edit in Lyrics", leadingSystemImage: "pencil", grouped: true, action: onEditInLyrics)
                SheetOptionRow(
                    label: "Change section tag…",
                    leadingSystemImage: "tag",
                    grouped: true,
                    showTopDivider: true,
                    action: onRetag
                )
            }

            SheetOptionRow(label: "Delete section", leadingSystemImage: "trash", destructive: true, action: onDelete)
        }
    }
}

private struct NoteOptionsSheet: View {
    let note: Note
    let voiceTake: Take?
    let isPlayingVoice: Bool
    let onToggleVoicePlay: (Take) -> Void
    let onViewInNotes: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let noteTitle = note.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (note.voiceTakeId != nil ? "Voice note" : "Photo note")
            : note.bodyText

        DetailSheetChrome(
            title: noteTitle,
            subtitle: "Note · \(SongFormatters.relativeTimeLabel(for: note.meta.updatedAt))",
            onDismiss: onDismiss
        ) {
            SheetOptionGroup {
                if let voiceTake {
                    SheetOptionRow(
                        label: isPlayingVoice ? "Pause voice note" : "Play voice note",
                        leadingSystemImage: isPlayingVoice ? "pause.fill" : "play.fill",
                        accent: isPlayingVoice,
                        grouped: true
                    ) {
                        onToggleVoicePlay(voiceTake)
                    }
                }

                SheetOptionRow(
                    label: "View in Notes",
                    leadingSystemImage: "eye",
                    grouped: true,
                    showTopDivider: voiceTake != nil,
                    action: onViewInNotes
                )

                if note.voiceTakeId == nil {
                    SheetOptionRow(
                        label: "Edit note",
                        leadingSystemImage: "pencil",
                        grouped: true,
                        showTopDivider: true,
                        action: onEdit
                    )
                }
            }

            SheetOptionRow(label: "Delete note", leadingSystemImage: "trash", destructive: true, action: onDelete)
        }
    }
}

private struct DetailTextInputSheet: View {
    @Environment(\.semanticColors) private var colors

    let title: String
    let fieldLabel: String
    let confirmLabel: String
    let onConfirm: (String) -> Void
    let onDismiss: () -> Void

    @State private var text: String
    @FocusState private var isFocused: Bool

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
        DetailSheetChrome(title: title, onDismiss: onDismiss) {
            SheetOptionGroup {
                VStack(alignment: .leading, spacing: 12) {
                    TextField(fieldLabel, text: $text)
                        .font(SongPadFonts.bodyMedium)
                        .foregroundStyle(colors.text)
                        .tint(colors.accent)
                        .focused($isFocused)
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
            isFocused = true
        }
    }
}

private struct DetailConfirmSheet: View {
    @Environment(\.semanticColors) private var colors

    let title: String
    let message: String
    let confirmLabel: String
    let onConfirm: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        DetailSheetChrome(title: title, subtitle: message, onDismiss: onDismiss) {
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

private struct SongDetailImportSheet: View {
    @Environment(\.semanticColors) private var colors

    let state: SongDetailImportSheetState
    let onPickFile: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        DetailSheetChrome(
            title: "Import into song",
            subtitle: "Add an audio recording or MIDI as a take, or append lyrics from a .txt file.",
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
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title)
                            .font(SongPadFonts.body(size: 14.5, weight: .semibold, relativeTo: .subheadline))
                            .foregroundStyle(state.isError ? colors.destructive : colors.text)
                        if let body = state.statusBody {
                            Text(body)
                                .font(SongPadFonts.bodySmall)
                                .foregroundStyle(colors.textSecondary)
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
