import SongPadModel
import SongPadUI
import SwiftUI

public struct SongDetailScreen: View {
    @Environment(\.semanticColors) private var colors
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @Bindable private var store: SongDetailStore
    private let songId: String
    private let initialTab: SongDetailTab
    private let onBack: () -> Void
    private let onRecord: (String) -> Void
    private let onExport: (String) -> Void
    private let onSearchInSong: (String) -> Void
    private let onExportTake: (_ songId: String, _ takeId: String) -> Void
    private let onRequestImport: ((String) -> Void)?
    private let onLaunchPiano: (String) -> Void
    private let onLaunchLyrics: (String) -> Void

    @State private var scrollTarget: String?

    public init(
        store: SongDetailStore,
        songId: String,
        initialTab: SongDetailTab = .home,
        targetId: String? = nil,
        onBack: @escaping () -> Void,
        onRecord: @escaping (String) -> Void,
        onExport: @escaping (String) -> Void,
        onSearchInSong: @escaping (String) -> Void = { _ in },
        onExportTake: @escaping (_ songId: String, _ takeId: String) -> Void = { _, _ in },
        onRequestImport: ((String) -> Void)? = nil,
        onLaunchPiano: @escaping (String) -> Void = { _ in },
        onLaunchLyrics: @escaping (String) -> Void = { _ in }
    ) {
        self.store = store
        self.songId = songId
        self.initialTab = initialTab
        self._scrollTarget = State(initialValue: targetId)
        self.onBack = onBack
        self.onRecord = onRecord
        self.onExport = onExport
        self.onSearchInSong = onSearchInSong
        self.onExportTake = onExportTake
        self.onRequestImport = onRequestImport
        self.onLaunchPiano = onLaunchPiano
        self.onLaunchLyrics = onLaunchLyrics
    }

    private var isCompactLandscape: Bool {
        verticalSizeClass == .compact
    }

    private var navigationTitleText: String {
        if case .loaded(let song, _, _, _, _, _, _, _, _, _, _) = store.state {
            return song.name
        }
        return "Song"
    }

    public var body: some View {
        Group {
            switch store.state {
            case .loading:
                VStack {
                    SongPadTopBar(title: nil, onBack: guardedBack)
                    Spacer()
                }

            case .notFound:
                VStack {
                    SongPadTopBar(title: nil, onBack: guardedBack)
                    EmptyState(
                        systemImage: "music.note",
                        title: "This song is gone",
                        body: "It may have been deleted.",
                        actionLabel: "Back to library",
                        onAction: onBack
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

            case .loaded(
                let song,
                let tab,
                let activity,
                let takesState,
                let lyricsState,
                let notesState,
                let nowPlaying,
                let isSelectionMode,
                let selectedTakeIds,
                let activeSongReminder,
                _
            ):
                SongDetailLoadedBody(
                    store: store,
                    song: song,
                    tab: tab,
                    activity: activity,
                    takesState: takesState,
                    lyricsState: lyricsState,
                    notesState: notesState,
                    nowPlaying: nowPlaying,
                    isSelectionMode: isSelectionMode,
                    selectedTakeIds: selectedTakeIds,
                    activeSongReminder: activeSongReminder,
                    isCompactLandscape: isCompactLandscape,
                    scrollTarget: $scrollTarget,
                    onBack: guardedBack,
                    onRecord: { onRecord(song.id) },
                    onExport: { onExport(song.id) },
                    onSearchInSong: { onSearchInSong(song.id) },
                    onImport: {
                        if let onRequestImport {
                            onRequestImport(song.id)
                        } else {
                            store.openImportDialog()
                        }
                    },
                    onLaunchPiano: { onLaunchPiano(song.id) },
                    onLaunchLyrics: { onLaunchLyrics(song.id) }
                )
            }
        }
        .background(colors.bg.ignoresSafeArea())
        .navigationTitle(navigationTitleText)
        .navigationBarBackButtonHidden(true)
        .modifier(SongDetailHiddenNavigationTitleModifier())
        .task(id: songId) {
            store.bind(id: songId, initialTab: initialTab)
        }
        .onChange(of: store.didDeleteSongCount) { _, _ in
            onBack()
        }
        .onDisappear {
            store.flushPendingLyricsEdits()
            store.stopPianoAudition()
        }
        .sheet(item: $store.dialog) { presented in
            SongDetailSheetRouter(
                store: store,
                dialog: presented,
                songState: store.state,
                onExport: onExport,
                onExportTake: onExportTake,
                onNavigateToRef: { targetTab, targetId in
                    store.selectTab(targetTab)
                    scrollTarget = targetId
                }
            )
        }
    }

    private func guardedBack() {
        store.flushPendingLyricsEdits()
        if store.recordingVoiceNote {
            Task { await store.stopVoiceNote() }
        } else if case .loaded(_, _, _, _, _, _, _, let isSelectionMode, _, _, _) = store.state, isSelectionMode {
            store.exitTakeSelectionMode()
        } else {
            onBack()
        }
    }
}

private struct SongDetailHiddenNavigationTitleModifier: ViewModifier {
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

private struct SongDetailLoadedBody: View {
    @Environment(\.semanticColors) private var colors

    @Bindable var store: SongDetailStore
    let song: Song
    let tab: SongDetailTab
    let activity: [SongActivity]
    let takesState: TakeListState
    let lyricsState: LyricsState
    let notesState: NotesState
    let nowPlaying: NowPlaying?
    let isSelectionMode: Bool
    let selectedTakeIds: Set<String>
    let activeSongReminder: ReminderItem?
    let isCompactLandscape: Bool
    @Binding var scrollTarget: String?
    let onBack: () -> Void
    let onRecord: () -> Void
    let onExport: () -> Void
    let onSearchInSong: () -> Void
    let onImport: () -> Void
    let onLaunchPiano: () -> Void
    let onLaunchLyrics: () -> Void

    private var showSelectionBar: Bool {
        isSelectionMode && tab == .takes
    }

    private var showPlaybackOverlay: Bool {
        nowPlaying != nil && !showSelectionBar
    }

    private var showPortraitCaptureDock: Bool {
        !isCompactLandscape && tab != .notes && nowPlaying == nil && !isSelectionMode
    }

    var body: some View {
        VStack(spacing: 0) {
            if isCompactLandscape {
                CompactLandscapeDetailHeader(
                    songName: song.name,
                    selectedTab: tab,
                    onBack: onBack,
                    onRename: { store.showDialog(.renameSong) },
                    onSelectTab: { store.selectTab($0) },
                    onSearchInSong: onSearchInSong,
                    onOpenOptions: { store.showDialog(.songOptions) }
                )
            } else {
                PortraitDetailHeader(
                    songName: song.name,
                    selectedTab: tab,
                    onBack: onBack,
                    onRename: { store.showDialog(.renameSong) },
                    onSelectTab: { store.selectTab($0) },
                    onSearchInSong: onSearchInSong,
                    onOpenOptions: { store.showDialog(.songOptions) }
                )
            }

            ZStack(alignment: .bottom) {
                TabView(selection: $store.selectedTab) {
                    SongDetailHomeTab(
                        song: song,
                        activity: activity,
                        activeSongReminder: activeSongReminder,
                        hasNowPlaying: nowPlaying != nil,
                        onToggleFavorite: { Task { await store.toggleFavorite() } },
                        onOpenReminderSheet: { store.showDialog(.setReminder(targetTake: nil)) },
                        onRecord: onRecord,
                        onLaunchPiano: onLaunchPiano,
                        onLaunchLyrics: onLaunchLyrics,
                        onSelectTab: { store.selectTab($0) },
                        onTogglePlayTake: { store.togglePlayPause($0) },
                        onOpenTakeOptions: { store.showDialog(.takeOptions($0)) },
                        onOpenSectionOptions: { store.showDialog(.sectionOptions($0)) },
                        onOpenNoteOptions: { store.showDialog(.noteOptions($0)) }
                    )
                    .tag(SongDetailTab.home)

                    SongDetailLyricsTab(
                        store: store,
                        state: lyricsState,
                        scrollTarget: scrollTarget,
                        onScrolled: { scrollTarget = nil }
                    )
                    .tag(SongDetailTab.lyrics)

                    SongDetailTakesTab(
                        store: store,
                        state: takesState,
                        nowPlaying: nowPlaying,
                        isSelectionMode: isSelectionMode,
                        selectedTakeIds: selectedTakeIds,
                        scrollTarget: scrollTarget,
                        onScrolled: { scrollTarget = nil },
                        onRecord: onRecord
                    )
                    .tag(SongDetailTab.takes)

                    SongDetailNotesTab(
                        store: store,
                        state: notesState,
                        sections: lyricsState.documentOrNull?.sections ?? [],
                        takes: takesState.takesOrEmpty,
                        nowPlaying: nowPlaying,
                        scrollTarget: scrollTarget,
                        onScrolled: { scrollTarget = nil },
                        onNavigateToRef: { targetTab, targetId in
                            store.selectTab(targetTab)
                            scrollTarget = targetId
                        }
                    )
                    .tag(SongDetailTab.notes)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let nowPlaying, showPlaybackOverlay {
                    SongDetailPlaybackOverlay(
                        store: store,
                        nowPlaying: nowPlaying,
                        showQuickRecordFab: tab != .notes && !isCompactLandscape,
                        onRecord: onRecord
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if showPortraitCaptureDock {
                    SongDetailCaptureBottomBar(
                        onLaunchLyrics: onLaunchLyrics,
                        onLaunchPiano: onLaunchPiano,
                        onImport: onImport,
                        onExport: onExport,
                        onRecord: onRecord
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.22), value: showPlaybackOverlay)
            .animation(.easeInOut(duration: 0.22), value: showPortraitCaptureDock)

            if showSelectionBar {
                BatchTakeSelectionBottomBar(
                    selectedCount: selectedTakeIds.count,
                    onCancel: { store.exitTakeSelectionMode() },
                    onDelete: { store.requestDeleteSelectedTakes() }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showSelectionBar)
    }
}

private struct PortraitDetailHeader: View {
    @Environment(\.semanticColors) private var colors

    let songName: String
    let selectedTab: SongDetailTab
    let onBack: () -> Void
    let onRename: () -> Void
    let onSelectTab: (SongDetailTab) -> Void
    let onSearchInSong: () -> Void
    let onOpenOptions: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                IconAction(
                    systemImage: "chevron.left",
                    accessibilityLabel: "Back",
                    style: .outlined,
                    action: onBack
                )

                Button(action: onRename) {
                    Text(songName)
                        .font(SongPadFonts.heading(size: 21, relativeTo: .title3))
                        .foregroundStyle(colors.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Rename \(songName)")

                IconAction(
                    systemImage: "magnifyingglass",
                    accessibilityLabel: "Search in song",
                    style: .outlined,
                    action: onSearchInSong
                )

                IconAction(
                    systemImage: "ellipsis",
                    accessibilityLabel: "Song options",
                    style: .outlined,
                    action: onOpenOptions
                )
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 6)

            SongDetailUnderlineTabs(
                selectedTab: selectedTab,
                compact: false,
                onSelectTab: onSelectTab
            )
            .padding(.bottom, 8)
        }
    }
}

private struct CompactLandscapeDetailHeader: View {
    @Environment(\.semanticColors) private var colors

    let songName: String
    let selectedTab: SongDetailTab
    let onBack: () -> Void
    let onRename: () -> Void
    let onSelectTab: (SongDetailTab) -> Void
    let onSearchInSong: () -> Void
    let onOpenOptions: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            IconAction(
                systemImage: "chevron.left",
                accessibilityLabel: "Back",
                style: .outlined,
                action: onBack
            )

            Button(action: onRename) {
                Text(songName)
                    .font(SongPadFonts.heading(size: 17, relativeTo: .headline))
                    .foregroundStyle(colors.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(minWidth: 80, maxWidth: 180, alignment: .leading)
            }
            .buttonStyle(.plain)

            SongDetailUnderlineTabs(
                selectedTab: selectedTab,
                compact: true,
                onSelectTab: onSelectTab
            )
            .frame(maxWidth: .infinity)

            IconAction(
                systemImage: "magnifyingglass",
                accessibilityLabel: "Search in song",
                style: .outlined,
                action: onSearchInSong
            )

            IconAction(
                systemImage: "ellipsis",
                accessibilityLabel: "Song options",
                style: .outlined,
                action: onOpenOptions
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }
}

private struct SongDetailUnderlineTabs: View {
    @Environment(\.semanticColors) private var colors

    let selectedTab: SongDetailTab
    let compact: Bool
    let onSelectTab: (SongDetailTab) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(SongDetailTab.allCases) { item in
                let isSelected = selectedTab == item
                Button {
                    onSelectTab(item)
                } label: {
                    VStack(spacing: 0) {
                        Text(item.label.uppercased())
                            .font(SongPadFonts.body(
                                size: 12.5,
                                weight: isSelected ? .bold : .medium,
                                relativeTo: .caption
                            ))
                            .tracking(0.8)
                            .foregroundStyle(isSelected ? colors.accent : colors.textSecondary)
                            .padding(.vertical, compact ? 8 : 12)

                        ZStack(alignment: .bottom) {
                            Rectangle()
                                .fill(colors.divider.opacity(0.45))
                                .frame(height: 0.5)

                            if isSelected {
                                Capsule()
                                    .fill(colors.accent)
                                    .frame(height: 2.5)
                                    .padding(.horizontal, 14)
                            }
                        }
                        .frame(height: 2.5)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
    }
}

private struct SongDetailPlaybackOverlay: View {
    @Environment(\.semanticColors) private var colors

    let store: SongDetailStore
    let nowPlaying: NowPlaying
    let showQuickRecordFab: Bool
    let onRecord: () -> Void

    var body: some View {
        let isPianoTake = nowPlaying.take.type == .piano
            || nowPlaying.take.type == .voicePiano
            || nowPlaying.pianoTimeline.isNotEmpty

        VStack(spacing: 0) {
            if showQuickRecordFab {
                HStack {
                    Spacer()
                    RecordButton(
                        isRecording: false,
                        size: Dimens.recordFabDetail,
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
                        Task { await store.savePianoNotesToSongNotes(take: nowPlaying.take, timeline: nowPlaying.pianoTimeline) }
                    },
                    saveToNotesFeedback: "Saved ✓",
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

private struct SongDetailCaptureBottomBar: View {
    @Environment(\.semanticColors) private var colors

    let onLaunchLyrics: () -> Void
    let onLaunchPiano: () -> Void
    let onImport: () -> Void
    let onExport: () -> Void
    let onRecord: () -> Void

    var body: some View {
        HStack {
            DockCircleButton(systemImage: "text.alignleft", accessibilityLabel: "Record with Lyrics", action: onLaunchLyrics)
            Spacer()
            DockCircleButton(systemImage: "pianokeys", accessibilityLabel: "Record with Piano", action: onLaunchPiano)
            Spacer()

            Menu {
                Button("Import into song", systemImage: "doc.badge.plus", action: onImport)
                Button("Export & share", systemImage: "square.and.arrow.up", action: onExport)
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(colors.accent)
                    .frame(width: 52, height: 52)
                    .background(colors.surface, in: Circle())
                    .shadow(color: colors.text.opacity(colors.isDark ? 0.25 : 0.12), radius: 7, x: 0, y: 3)
            }
            .accessibilityLabel("Import or export song")

            Spacer()

            Button(action: onRecord) {
                HStack(spacing: 8) {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 18, weight: .semibold))
                    Text("Record")
                        .font(SongPadFonts.body(size: 15, weight: .semibold, relativeTo: .callout))
                        .lineLimit(1)
                }
                .foregroundStyle(colors.onAccent)
                .padding(.horizontal, 20)
                .frame(height: 52)
                .background(colors.record, in: Capsule())
                .shadow(color: colors.text.opacity(colors.isDark ? 0.30 : 0.16), radius: 8, x: 0, y: 4)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Record voice")
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 14)
        .background(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: colors.bg.opacity(0.28), location: 0.55),
                    .init(color: colors.bg.opacity(0.65), location: 0.80),
                    .init(color: colors.bg.opacity(0.92), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
}

private struct DockCircleButton: View {
    @Environment(\.semanticColors) private var colors

    let systemImage: String
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(colors.accent)
                .frame(width: 52, height: 52)
                .background(colors.surface, in: Circle())
                .shadow(color: colors.text.opacity(colors.isDark ? 0.25 : 0.12), radius: 7, x: 0, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}
