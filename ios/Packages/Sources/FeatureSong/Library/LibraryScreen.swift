import SongPadModel
import SongPadUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

public struct LibraryScreen: View {
    @Environment(\.semanticColors) private var colors
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @Bindable private var store: LibraryStore
    private let hasUnreadReminders: Bool
    private let onOpenSong: (String) -> Void
    private let onOpenSettings: () -> Void
    private let onOpenReminders: () -> Void
    private let onRecord: () -> Void
    private let onExportSong: (String) -> Void
    private let onSetSongReminder: (Song) -> Void
    private let onOpenLyrics: (_ songId: String, _ sectionId: String) -> Void
    private let onOpenNotes: (_ songId: String, _ noteId: String) -> Void
    private let onOpenTakes: (_ songId: String, _ takeId: String) -> Void
    private let onBottomBarVisibilityChange: (Bool) -> Void

    @State private var searchExpanded = false

    public init(
        store: LibraryStore,
        hasUnreadReminders: Bool = false,
        onOpenSong: @escaping (String) -> Void,
        onOpenSettings: @escaping () -> Void,
        onOpenReminders: @escaping () -> Void = {},
        onRecord: @escaping () -> Void,
        onExportSong: @escaping (String) -> Void = { _ in },
        onSetSongReminder: @escaping (Song) -> Void = { _ in },
        onOpenLyrics: @escaping (_ songId: String, _ sectionId: String) -> Void = { _, _ in },
        onOpenNotes: @escaping (_ songId: String, _ noteId: String) -> Void = { _, _ in },
        onOpenTakes: @escaping (_ songId: String, _ takeId: String) -> Void = { _, _ in },
        onBottomBarVisibilityChange: @escaping (Bool) -> Void = { _ in }
    ) {
        self.store = store
        self.hasUnreadReminders = hasUnreadReminders
        self.onOpenSong = onOpenSong
        self.onOpenSettings = onOpenSettings
        self.onOpenReminders = onOpenReminders
        self.onRecord = onRecord
        self.onExportSong = onExportSong
        self.onSetSongReminder = onSetSongReminder
        self.onOpenLyrics = onOpenLyrics
        self.onOpenNotes = onOpenNotes
        self.onOpenTakes = onOpenTakes
        self.onBottomBarVisibilityChange = onBottomBarVisibilityChange
    }

    private var isCompactLandscape: Bool {
        verticalSizeClass == .compact
    }

    private var isSearchActive: Bool {
        searchExpanded || !store.searchQuery.isEmpty
    }

    private var shouldShowBottomDock: Bool {
        !store.state.isTakeSelectionMode && !isSearchActive && (isCompactLandscape || store.state.nowPlaying == nil)
    }

    public var body: some View {
        VStack(spacing: 0) {
            if isCompactLandscape {
                CompactLandscapeLibraryHeader(
                    isSearchActive: isSearchActive,
                    query: $store.searchQueryText,
                    hasUnreadReminders: hasUnreadReminders,
                    selectedFilter: store.state.filter,
                    sortOrder: store.state.sortOrder,
                    onOpenSort: { store.openSortSheet() },
                    onSelectFilter: { store.setFilter($0) },
                    onSearchClick: { searchExpanded = true },
                    onCloseSearch: {
                        searchExpanded = false
                        store.clearSearch()
                    },
                    onOpenReminders: onOpenReminders,
                    onOpenSettings: onOpenSettings
                )
            } else {
                LibraryHeaderView(
                    hasUnreadReminders: hasUnreadReminders,
                    searchActive: isSearchActive,
                    onSearchClick: {
                        if isSearchActive {
                            searchExpanded = false
                            store.clearSearch()
                        } else {
                            searchExpanded = true
                        }
                    },
                    onOpenReminders: onOpenReminders,
                    onOpenSettings: onOpenSettings
                )

                ExpandableSearchBar(
                    expanded: isSearchActive,
                    query: $store.searchQueryText,
                    placeholder: "Search songs, lyrics, notes",
                    onCollapse: {
                        searchExpanded = false
                        store.clearSearch()
                    }
                )
            }

            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    if !store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        LibraryInlineSearchResultsView(
                            query: store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines),
                            results: store.searchResults,
                            onOpenSong: onOpenSong,
                            onOpenLyrics: onOpenLyrics,
                            onOpenStandaloneLyrics: { docId in store.openStandaloneLyrics(documentId: docId) },
                            onOpenNotes: onOpenNotes,
                            onOpenTakes: onOpenTakes
                        )
                    } else {
                        LibraryRecoveryBanner(
                            state: store.recoveryState,
                            onKeep: { Task { await store.keepRecovered() } },
                            onRequestDiscard: { store.requestDiscardRecovered() },
                            onCancelDiscard: { store.cancelDiscardRecovered() },
                            onConfirmDiscard: { Task { await store.confirmDiscardRecovered() } },
                            onDismissRestored: { store.dismissRecovered() }
                        )

                        if !isCompactLandscape {
                            LibraryFilterSortRow(
                                selectedFilter: store.state.filter,
                                sortOrder: store.state.sortOrder,
                                onOpenSort: { store.openSortSheet() },
                                onSelectFilter: { store.setFilter($0) }
                            )
                        }

                        if case .firstSaveDisclosure = store.state.disclosure {
                            InlineDisclosure(
                                text: "Recording in Standard quality. Lossless uses about 3× the space and applies to new recordings only.",
                                actionLabel: "Change →",
                                onAction: onOpenSettings,
                                onDismiss: { Task { await store.dismissDisclosure() } }
                            )
                            .padding(.horizontal, Spacing.screen)
                            .padding(.vertical, Spacing.xs)
                        }

                        if let errorMsg = store.state.playbackError {
                            LibraryPlaybackErrorBanner(
                                message: errorMsg,
                                onDismiss: { store.dismissPlaybackError() }
                            )
                            .padding(.horizontal, Spacing.screen)
                            .padding(.vertical, Spacing.xs)
                        }

                        LibraryMainContent(
                            store: store,
                            isCompactLandscape: isCompactLandscape,
                            onRecord: onRecord,
                            onOpenSong: onOpenSong
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let nowPlaying = store.state.nowPlaying, !store.state.isTakeSelectionMode {
                    LibraryPlaybackOverlay(
                        store: store,
                        nowPlaying: nowPlaying,
                        isCompactLandscape: isCompactLandscape,
                        onRecord: onRecord
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.22), value: store.state.nowPlaying != nil)

            if store.state.isTakeSelectionMode {
                BatchTakeSelectionBottomBar(
                    selectedCount: store.state.selectedTakeIds.count,
                    onCancel: { store.exitTakeSelectionMode() },
                    onDelete: { store.requestDeleteSelectedTakes() }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(colors.bg.ignoresSafeArea())
        .navigationTitle("Songs")
        .modifier(HiddenNavigationTitleModifier())
        .animation(.easeInOut(duration: 0.2), value: store.state.isTakeSelectionMode)
        .onAppear {
            onBottomBarVisibilityChange(shouldShowBottomDock)
        }
        .onChange(of: shouldShowBottomDock) { _, visible in
            onBottomBarVisibilityChange(visible)
        }
        .onDisappear {
            store.stopPianoAudition()
            onBottomBarVisibilityChange(true)
        }
        .sheet(item: $store.sheet) { presented in
            LibrarySheetRouter(
                store: store,
                sheet: presented,
                onOpenSong: onOpenSong,
                onExportSong: onExportSong,
                onSetSongReminder: onSetSongReminder
            )
        }
    }
}

private struct HiddenNavigationTitleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .toolbarTitleDisplayMode(.inline)
                .toolbar(removing: .title)
        } else {
            content.navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct LibraryHeaderView: View {
    @Environment(\.semanticColors) private var colors

    let hasUnreadReminders: Bool
    let searchActive: Bool
    let onSearchClick: () -> Void
    let onOpenReminders: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            SongPadBrandEmblem(size: 40)

            Text("Songs")
                .font(SongPadFonts.heading(size: 25, relativeTo: .title2))
                .foregroundStyle(colors.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)

            HeaderActionCluster(
                onSearchClick: onSearchClick,
                onRemindersClick: onOpenReminders,
                onSettingsClick: onOpenSettings,
                hasUnreadReminders: hasUnreadReminders,
                searchActive: searchActive
            )
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }
}

private struct CompactLandscapeLibraryHeader: View {
    @Environment(\.semanticColors) private var colors

    let isSearchActive: Bool
    @Binding var query: String
    let hasUnreadReminders: Bool
    let selectedFilter: LibraryFilter
    let sortOrder: LibrarySortOrder
    let onOpenSort: () -> Void
    let onSelectFilter: (LibraryFilter) -> Void
    let onSearchClick: () -> Void
    let onCloseSearch: () -> Void
    let onOpenReminders: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        if isSearchActive {
            HStack(spacing: 8) {
                IconAction(
                    systemImage: "chevron.left",
                    accessibilityLabel: "Close search",
                    style: .outlined,
                    action: onCloseSearch
                )
                PillSearchBar(
                    query: $query,
                    placeholder: "Search songs, lyrics, notes",
                    autoFocus: true,
                    onDismiss: onCloseSearch
                )
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, 6)
        } else {
            HStack(spacing: 10) {
                SongPadBrandEmblem(size: 32)
                Text("Songs")
                    .font(SongPadFonts.heading(size: 20, relativeTo: .title3))
                    .foregroundStyle(colors.text)
                    .lineLimit(1)

                SortCircleButton(sortOrder: sortOrder, size: 30, action: onOpenSort)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(LibraryFilter.allCases) { item in
                            FilterPill(item.label, selected: selectedFilter == item) {
                                onSelectFilter(item)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)

                HeaderActionCluster(
                    onSearchClick: onSearchClick,
                    onRemindersClick: onOpenReminders,
                    onSettingsClick: onOpenSettings,
                    hasUnreadReminders: hasUnreadReminders,
                    searchActive: false
                )
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, 6)
        }
    }
}

private struct LibraryFilterSortRow: View {
    @Environment(\.semanticColors) private var colors

    let selectedFilter: LibraryFilter
    let sortOrder: LibrarySortOrder
    let onOpenSort: () -> Void
    let onSelectFilter: (LibraryFilter) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Spacer().frame(width: Spacing.screen)
            SortCircleButton(sortOrder: sortOrder, size: 34, action: onOpenSort)

            Rectangle()
                .fill(colors.divider)
                .frame(width: 1, height: 20)
                .padding(.horizontal, 8)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(LibraryFilter.allCases) { item in
                        FilterPill(item.label, selected: selectedFilter == item) {
                            onSelectFilter(item)
                        }
                    }
                    Spacer().frame(width: Spacing.screen)
                }
            }
        }
        .padding(.vertical, 10)
    }
}

private struct SortCircleButton: View {
    @Environment(\.semanticColors) private var colors

    let sortOrder: LibrarySortOrder
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        let isCustomSort = sortOrder != .lastUpdated
        Button(action: action) {
            Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(isCustomSort ? colors.accent : colors.text.opacity(0.78))
                .frame(width: size, height: size)
                .background(isCustomSort ? colors.accentSoft : .clear, in: Circle())
                .overlay {
                    Circle().strokeBorder(isCustomSort ? colors.accent.opacity(0.45) : colors.divider, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sort songs (\(sortOrder.label))")
    }
}

private struct LibraryMainContent: View {
    @Bindable var store: LibraryStore
    let isCompactLandscape: Bool
    let onRecord: () -> Void
    let onOpenSong: (String) -> Void

    var body: some View {
        switch store.state {
        case .loading:
            Spacer()
        case .emptyLibrary:
            EmptyState(
                systemImage: "waveform",
                title: "Nothing here yet",
                body: "Hit Record to capture a melody, piano riff, or lyric idea.",
                actionLabel: "Record",
                onAction: onRecord
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .populated, .filtered:
            LibrarySongListView(
                store: store,
                songs: store.state.songs,
                unassignedTakes: store.state.unassignedTakes,
                unassignedLyrics: store.state.unassignedLyrics,
                nowPlaying: store.state.nowPlaying,
                filter: store.state.filter,
                activeReminderSongIds: store.state.activeReminderSongIds,
                isTakeSelectionMode: store.state.isTakeSelectionMode,
                selectedTakeIds: store.state.selectedTakeIds,
                isCompactLandscape: isCompactLandscape,
                onOpenSong: onOpenSong
            )
        }
    }
}

private struct LibrarySongListView: View {
    @Environment(\.semanticColors) private var colors

    let store: LibraryStore
    let songs: [Song]
    let unassignedTakes: [Take]
    let unassignedLyrics: [LyricsDocument]
    let nowPlaying: NowPlaying?
    let filter: LibraryFilter
    let activeReminderSongIds: Set<String>
    let isTakeSelectionMode: Bool
    let selectedTakeIds: Set<String>
    let isCompactLandscape: Bool
    let onOpenSong: (String) -> Void

    private var bottomPadding: CGFloat {
        if isTakeSelectionMode { return 16 }
        if nowPlaying != nil { return isCompactLandscape ? 82 : 168 }
        return isCompactLandscape ? 20 : 112
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: Spacing.cardGap) {
                if (!unassignedTakes.isEmpty || !unassignedLyrics.isEmpty) && filter == .all {
                    LibraryUnfiledSection(
                        store: store,
                        unassignedTakes: unassignedTakes,
                        unassignedLyrics: unassignedLyrics,
                        nowPlayingTakeId: nowPlaying?.take.id,
                        isPlaying: nowPlaying?.isPlaying == true,
                        isTakeSelectionMode: isTakeSelectionMode,
                        selectedTakeIds: selectedTakeIds
                    )
                }

                if songs.isEmpty {
                    Text(
                        filter == .reminders
                            ? "No songs with active reminders yet."
                            : "No \(filter.label.lowercased()) songs yet."
                    )
                    .font(SongPadFonts.bodyMedium)
                    .foregroundStyle(colors.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                }

                ForEach(songs) { song in
                    LibrarySongRow(
                        song: song,
                        hasActiveReminder: activeReminderSongIds.contains(song.id),
                        onClick: { onOpenSong(song.id) },
                        onToggleFavorite: { Task { await store.toggleFavorite(songId: song.id) } },
                        onMoreClick: { store.openSongOptions(song) }
                    )
                }

                Spacer().frame(height: bottomPadding)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, 4)
        }
    }
}

private struct LibraryUnfiledSection: View {
    @Environment(\.semanticColors) private var colors

    let store: LibraryStore
    let unassignedTakes: [Take]
    let unassignedLyrics: [LyricsDocument]
    let nowPlayingTakeId: String?
    let isPlaying: Bool
    let isTakeSelectionMode: Bool
    let selectedTakeIds: Set<String>

    private var allUnfiledSelected: Bool {
        !unassignedTakes.isEmpty && unassignedTakes.allSatisfy { selectedTakeIds.contains($0.id) }
    }

    var body: some View {
        UnfiledTakesContainer {
            if !unassignedTakes.isEmpty {
                if isTakeSelectionMode {
                    HStack(spacing: 8) {
                        Text("\(selectedTakeIds.count) selected")
                            .font(SongPadFonts.body(size: 11, weight: .semibold, relativeTo: .caption2))
                            .foregroundStyle(colors.accent800)

                        Button {
                            store.selectAllUnfiledTakes()
                        } label: {
                            Text(allUnfiledSelected ? "Deselect all" : "Select all")
                                .font(SongPadFonts.body(size: 11, weight: .semibold, relativeTo: .caption2))
                                .foregroundStyle(allUnfiledSelected ? colors.onAccent : colors.accent800)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(allUnfiledSelected ? colors.accent : colors.surface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    Button {
                        store.enterTakeSelectionMode()
                    } label: {
                        Text("Select")
                            .font(SongPadFonts.body(size: 11, weight: .semibold, relativeTo: .caption2))
                            .foregroundStyle(colors.accent800)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(colors.surface.opacity(0.72), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        } content: {
            ForEach(unassignedTakes) { take in
                UnfiledTakeRow(
                    name: take.name,
                    metaLine: "\(DurationFormat.mmss(take.durationMs)) · \(take.type.displayLabel) · \(SongFormatters.relativeTimeLabel(for: take.meta.createdAt))",
                    isPlaying: nowPlayingTakeId == take.id && isPlaying,
                    selectionMode: isTakeSelectionMode,
                    selected: selectedTakeIds.contains(take.id),
                    onPlayPause: { store.togglePlayPause(take) },
                    onAssignToSong: { Task { await store.openAssignSheet(take) } },
                    onMoreClick: { store.openUnfiledTakeOptions(take) },
                    onSelect: { store.toggleTakeSelection(take.id) }
                )
            }

            if !isTakeSelectionMode {
                ForEach(unassignedLyrics) { doc in
                    let sectionCount = max(1, doc.nonEmptySectionCount)
                    let sectionLabel = "\(sectionCount) section\(sectionCount == 1 ? "" : "s")"
                    let snippet = doc.previewSnippet
                    let meta = snippet.isEmpty
                        ? "\(sectionLabel) · \(SongFormatters.relativeTimeLabel(for: doc.meta.updatedAt))"
                        : "\(sectionLabel) · \"\(snippet)\" · \(SongFormatters.relativeTimeLabel(for: doc.meta.updatedAt))"

                    UnfiledLyricsRow(
                        name: doc.name,
                        metaLine: meta,
                        onClick: { store.openStandaloneLyrics(documentId: doc.id) },
                        onAssignToSong: { Task { await store.openAssignLyricsSheet(doc) } },
                        onMoreClick: { store.openUnfiledLyricsOptions(doc) }
                    )
                }
            }
        }
    }
}

private struct LibrarySongRow: View {
    @Environment(\.semanticColors) private var colors

    let song: Song
    let hasActiveReminder: Bool
    let onClick: () -> Void
    let onToggleFavorite: () -> Void
    let onMoreClick: () -> Void

    var body: some View {
        let takeLabel = "\(song.takeCount) take\(song.takeCount == 1 ? "" : "s")"
        let lyricLabel = song.sectionCount > 0
            ? "\(song.sectionCount) section\(song.sectionCount == 1 ? "" : "s")"
            : "No lyrics yet"
        let statusLabel = hasActiveReminder ? "\(song.status.chipLabel) · Reminder" : song.status.chipLabel

        SongListItem(
            name: song.name,
            statusLabel: statusLabel,
            metaLine: SongFormatters.relativeTimeLabel(for: song.updatedAt),
            isFavorite: song.isFavorite,
            takeLabel: takeLabel,
            lyricLabel: lyricLabel,
            statusTone: song.status.chipTone,
            onClick: onClick,
            onToggleFavorite: onToggleFavorite,
            onMoreClick: onMoreClick
        )
    }
}

private struct LibraryPlaybackOverlay: View {
    @Environment(\.semanticColors) private var colors

    let store: LibraryStore
    let nowPlaying: NowPlaying
    let isCompactLandscape: Bool
    let onRecord: () -> Void

    var body: some View {
        let isPianoTake = nowPlaying.take.type == .piano
            || nowPlaying.take.type == .voicePiano
            || nowPlaying.pianoTimeline.isNotEmpty

        VStack(spacing: 0) {
            if !isCompactLandscape {
                HStack {
                    Spacer()
                    RecordButton(
                        isRecording: false,
                        size: 56,
                        haloWidth: 4,
                        action: onRecord
                    )
                }
                .padding(.trailing, 18)
                .padding(.bottom, 2)
            }

            if isPianoTake {
                ObservedPianoPlaybackDock(
                    controller: store.playbackController,
                    takeId: nowPlaying.take.id,
                    title: nowPlaying.take.name,
                    timeline: nowPlaying.pianoTimeline,
                    peaks: nowPlaying.peaks,
                    fallbackDurationMs: nowPlaying.durationMs,
                    onPlayPause: { store.togglePlayPause(nowPlaying.take) },
                    onDismiss: { store.dismissPlayer() },
                    onSaveToNotes: {
                        let text = nowPlaying.pianoTimeline.formatForSongNote(takeName: nowPlaying.take.name)
                        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            #if canImport(UIKit)
                            UIPasteboard.general.string = text
                            #endif
                        }
                    },
                    saveToNotesFeedback: "Copied ✓",
                    onAuditionNote: { store.auditionPianoNote($0) },
                    onStopAudition: { store.stopPianoAudition() }
                )
            } else {
                ObservedRibbonPlayer(
                    controller: store.playbackController,
                    takeId: nowPlaying.take.id,
                    title: nowPlaying.take.name,
                    subtitle: nowPlaying.take.type.displayLabel,
                    peaks: nowPlaying.peaks,
                    fallbackDurationMs: nowPlaying.durationMs,
                    onPlayPause: { store.togglePlayPause(nowPlaying.take) },
                    onDismiss: { store.dismissPlayer() }
                )
            }
        }
        .padding(.top, 18)
        .background(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: colors.bg.opacity(0.25), location: 0.35),
                    .init(color: colors.bg.opacity(0.68), location: 0.72),
                    .init(color: colors.bg.opacity(0.94), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
}

private struct LibraryPlaybackErrorBanner: View {
    @Environment(\.semanticColors) private var colors

    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(message)
                .font(SongPadFonts.body(size: 12.5, weight: .medium, relativeTo: .caption))
                .foregroundStyle(colors.destructive)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(colors.destructive)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss playback error")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(colors.recordSoft, in: RoundedRectangle(cornerRadius: Radii.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radii.card, style: .continuous)
                .strokeBorder(colors.destructive, lineWidth: 1)
        }
    }
}

private struct LibraryRecoveryBanner: View {
    @Environment(\.semanticColors) private var colors

    let state: LibraryRecoveryState
    let onKeep: () -> Void
    let onRequestDiscard: () -> Void
    let onCancelDiscard: () -> Void
    let onConfirmDiscard: () -> Void
    let onDismissRestored: () -> Void

    var body: some View {
        switch state {
        case .none:
            EmptyView()

        case .prompt(let orphans):
            let count = orphans.filter { !$0.isNoise }.count
            let totalMs = orphans.reduce(Int64(0)) { $0 + $1.durationMs }
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text(
                    count == 1
                        ? "We recovered \(DurationFormat.mmss(totalMs)) of an unfinished recording. Keep it?"
                        : "We recovered \(count) unfinished recordings (\(DurationFormat.mmss(totalMs)) total). Keep them?"
                )
                .font(SongPadFonts.bodyMedium)
                .foregroundStyle(colors.text)

                HStack(spacing: Spacing.sm) {
                    PrimaryButton("Keep", compact: true, action: onKeep)
                    SecondaryButton("Discard", destructive: true, compact: true, action: onRequestDiscard)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(colors.surface, in: RoundedRectangle(cornerRadius: Radii.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radii.card, style: .continuous)
                    .strokeBorder(colors.divider, lineWidth: 1)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.xs)

        case .restoring:
            Text("Restoring…")
                .font(SongPadFonts.bodyMedium)
                .foregroundStyle(colors.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.sm)

        case .restored(let takeIds):
            HStack(spacing: Spacing.sm) {
                Text(takeIds.isEmpty ? "Nothing worth keeping was found." : "Recovered as unassigned takes.")
                    .font(SongPadFonts.bodyMedium)
                    .foregroundStyle(colors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                SecondaryButton("OK", compact: true, action: onDismissRestored)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.sm)

        case .discardConfirm(let orphans):
            let totalMs = orphans.reduce(Int64(0)) { $0 + $1.durationMs }
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text("Discard unsaved recording?")
                    .font(SongPadFonts.heading(size: 16, relativeTo: .headline))
                    .foregroundStyle(colors.text)
                Text("This deletes \(DurationFormat.mmss(totalMs)) of audio permanently.")
                    .font(SongPadFonts.bodySmall)
                    .foregroundStyle(colors.textSecondary)
                HStack(spacing: Spacing.sm) {
                    SecondaryButton("Cancel", compact: true, action: onCancelDiscard)
                    SecondaryButton("Discard", destructive: true, compact: true, action: onConfirmDiscard)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(colors.surface, in: RoundedRectangle(cornerRadius: Radii.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radii.card, style: .continuous)
                    .strokeBorder(colors.destructive.opacity(0.6), lineWidth: 1)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.xs)
        }
    }
}

private struct LibraryInlineSearchResultsView: View {
    @Environment(\.semanticColors) private var colors

    let query: String
    let results: SearchResults?
    let onOpenSong: (String) -> Void
    let onOpenLyrics: (_ songId: String, _ sectionId: String) -> Void
    let onOpenStandaloneLyrics: (_ documentId: String) -> Void
    let onOpenNotes: (_ songId: String, _ noteId: String) -> Void
    let onOpenTakes: (_ songId: String, _ takeId: String) -> Void

    var body: some View {
        if let results {
            if results.isEmpty {
                EmptyState(
                    systemImage: "magnifyingglass",
                    title: "Nothing matched \"\(query)\"",
                    body: "Try another word — search checks song names, lyrics, notes, and takes."
                )
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Spacing.cardGap) {
                        if !results.songs.isEmpty {
                            SectionHeader("Songs")
                            ForEach(results.songs) { match in
                                InlineSearchResultCard(
                                    badge: "Song",
                                    badgeTone: .accent,
                                    title: match.name,
                                    snippet: highlightInlineSnippet(match.snippet, highlight: colors.accent)
                                ) {
                                    onOpenSong(match.songId)
                                }
                            }
                        }

                        if !results.lyrics.isEmpty {
                            SectionHeader("Lyrics")
                            ForEach(results.lyrics) { match in
                                InlineSearchResultCard(
                                    badge: match.label,
                                    badgeTone: .accent2,
                                    title: match.songId.isEmpty ? "Unfiled lyrics" : "Lyric section",
                                    snippet: highlightInlineSnippet(match.snippet, highlight: colors.accent)
                                ) {
                                    if !match.songId.isEmpty {
                                        onOpenLyrics(match.songId, match.sectionId)
                                    } else if !match.documentId.isEmpty {
                                        onOpenStandaloneLyrics(match.documentId)
                                    }
                                }
                            }
                        }

                        if !results.notes.isEmpty {
                            SectionHeader("Notes")
                            ForEach(results.notes) { match in
                                InlineSearchResultCard(
                                    badge: "Note",
                                    badgeTone: .neutral,
                                    title: "Song note",
                                    snippet: highlightInlineSnippet(match.snippet, highlight: colors.accent)
                                ) {
                                    onOpenNotes(match.songId, match.noteId)
                                }
                            }
                        }

                        if !results.takes.isEmpty {
                            SectionHeader("Takes")
                            ForEach(results.takes) { match in
                                InlineSearchResultCard(
                                    badge: "Take",
                                    badgeTone: .accent,
                                    title: match.name,
                                    snippet: highlightInlineSnippet(match.snippet, highlight: colors.accent)
                                ) {
                                    if let sid = match.songId {
                                        onOpenTakes(sid, match.takeId)
                                    }
                                }
                            }
                        }

                        Spacer().frame(height: Spacing.xxxl)
                    }
                    .padding(.horizontal, Spacing.screen)
                    .padding(.vertical, Spacing.sm)
                }
            }
        } else {
            VStack {
                Text("Searching…")
                    .font(SongPadFonts.bodyMedium)
                    .foregroundStyle(colors.textSecondary)
                    .padding(Spacing.screen)
                Spacer()
            }
        }
    }
}

private struct InlineSearchResultCard: View {
    @Environment(\.semanticColors) private var colors

    let badge: String
    let badgeTone: TagTone
    let title: String
    let snippet: AttributedString
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    TagChip(badge, tone: badgeTone)
                    Text(title)
                        .font(SongPadFonts.body(size: 14, weight: .semibold, relativeTo: .subheadline))
                        .foregroundStyle(colors.text)
                        .lineLimit(1)
                }
                let plain = String(snippet.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                if !plain.isEmpty && plain.caseInsensitiveCompare(title) != .orderedSame {
                    Text(snippet)
                        .font(SongPadFonts.bodySmall)
                        .foregroundStyle(colors.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(colors.surface, in: RoundedRectangle(cornerRadius: Radii.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radii.card, style: .continuous)
                    .strokeBorder(colors.divider, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }
}

private func highlightInlineSnippet(_ snippet: String, highlight: Color) -> AttributedString {
    var result = AttributedString()
    let openTag = "<b>"
    let closeTag = "</b>"
    var cursor = snippet.startIndex

    while cursor < snippet.endIndex {
        guard let openRange = snippet.range(of: openTag, range: cursor..<snippet.endIndex) else {
            result.append(AttributedString(String(snippet[cursor...])))
            break
        }
        if openRange.lowerBound > cursor {
            result.append(AttributedString(String(snippet[cursor..<openRange.lowerBound])))
        }
        let start = openRange.upperBound
        if let closeRange = snippet.range(of: closeTag, range: start..<snippet.endIndex) {
            var hit = AttributedString(String(snippet[start..<closeRange.lowerBound]))
            hit.foregroundColor = highlight
            hit.font = SongPadFonts.body(size: 12.5, weight: .bold, relativeTo: .caption)
            result.append(hit)
            cursor = closeRange.upperBound
        } else {
            var hit = AttributedString(String(snippet[start...]))
            hit.foregroundColor = highlight
            hit.font = SongPadFonts.body(size: 12.5, weight: .bold, relativeTo: .caption)
            result.append(hit)
            break
        }
    }
    return result
}
