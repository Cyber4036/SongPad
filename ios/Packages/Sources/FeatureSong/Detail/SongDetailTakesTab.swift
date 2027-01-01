import SongPadModel
import SongPadUI
import SwiftUI

internal struct SongDetailTakesTab: View {
    @Environment(\.semanticColors) private var colors
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @Bindable var store: SongDetailStore
    let state: TakeListState
    let nowPlaying: NowPlaying?
    let isSelectionMode: Bool
    let selectedTakeIds: Set<String>
    let scrollTarget: String?
    let onScrolled: () -> Void
    let onRecord: () -> Void

    private var visibleTakes: [Take] {
        state.takesOrEmpty
    }

    private var allSelected: Bool {
        !visibleTakes.isEmpty && visibleTakes.allSatisfy { selectedTakeIds.contains($0.id) }
    }

    private var isCompactLandscape: Bool {
        verticalSizeClass == .compact
    }

    var body: some View {
        VStack(spacing: 0) {
            if isSelectionMode {
                HStack(spacing: 8) {
                    Text(selectedTakeIds.isEmpty ? "Select takes" : "\(selectedTakeIds.count) selected")
                        .font(SongPadFonts.heading(size: 16, relativeTo: .headline))
                        .foregroundStyle(colors.text)

                    Spacer()

                    FilterPill(
                        allSelected ? "Deselect all" : "Select all",
                        selected: allSelected
                    ) {
                        store.selectAllVisibleTakes()
                    }

                    FilterPill("Cancel", selected: false) {
                        store.exitTakeSelectionMode()
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.bottom, 12)
            } else {
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(TakeFilter.allCases) { filter in
                                FilterPill(filter.label, selected: state.filter == filter) {
                                    store.setTakeFilter(filter)
                                }
                            }
                        }
                    }

                    if !visibleTakes.isEmpty {
                        FilterPill("Select", selected: false) {
                            store.enterTakeSelectionMode()
                        }
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.bottom, 12)
            }

            switch state {
            case .empty(let filter):
                EmptyState(
                    systemImage: "mic.fill",
                    title: "No takes",
                    body: filter == .all
                        ? "Record your first take for this song."
                        : "No \(filter.label) takes yet.",
                    actionLabel: "Record",
                    onAction: onRecord
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            case .unavailable(_, let takes, _, let reason):
                VStack(spacing: 0) {
                    Text(reason)
                        .font(SongPadFonts.bodyMedium)
                        .foregroundStyle(colors.warning)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Spacing.screen)
                        .padding(.bottom, Spacing.sm)

                    TakesListScrollView(
                        takes: takes,
                        nowPlayingTakeId: nowPlaying?.take.id,
                        isPlaying: nowPlaying?.isPlaying == true,
                        isSelectionMode: isSelectionMode,
                        selectedTakeIds: selectedTakeIds,
                        isCompactLandscape: isCompactLandscape,
                        scrollTarget: scrollTarget,
                        onScrolled: onScrolled,
                        onTogglePlay: { store.togglePlayPause($0) },
                        onToggleSelect: { store.toggleTakeSelection($0.id) },
                        onOpenOptions: { store.showDialog(.takeOptions($0)) }
                    )
                }

            case .populated(_, let takes),
                 .playing(_, let takes, _),
                 .transcoding(_, let takes, _, _):
                TakesListScrollView(
                    takes: takes,
                    nowPlayingTakeId: nowPlaying?.take.id,
                    isPlaying: nowPlaying?.isPlaying == true,
                    isSelectionMode: isSelectionMode,
                    selectedTakeIds: selectedTakeIds,
                    isCompactLandscape: isCompactLandscape,
                    scrollTarget: scrollTarget,
                    onScrolled: onScrolled,
                    onTogglePlay: { store.togglePlayPause($0) },
                    onToggleSelect: { store.toggleTakeSelection($0.id) },
                    onOpenOptions: { store.showDialog(.takeOptions($0)) }
                )
            }
        }
    }
}

private struct TakesListScrollView: View {
    let takes: [Take]
    let nowPlayingTakeId: String?
    let isPlaying: Bool
    let isSelectionMode: Bool
    let selectedTakeIds: Set<String>
    let isCompactLandscape: Bool
    let scrollTarget: String?
    let onScrolled: () -> Void
    let onTogglePlay: (Take) -> Void
    let onToggleSelect: (Take) -> Void
    let onOpenOptions: (Take) -> Void

    private var bottomPadding: CGFloat {
        if isSelectionMode { return 24 }
        return isCompactLandscape ? 80 : 120
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(takes) { take in
                        TakeRowView(
                            take: take,
                            isPlaying: nowPlayingTakeId == take.id && isPlaying,
                            selectionMode: isSelectionMode,
                            selected: selectedTakeIds.contains(take.id),
                            onTogglePlay: { onTogglePlay(take) },
                            onToggleSelect: { onToggleSelect(take) },
                            onOpenOptions: { onOpenOptions(take) }
                        )
                        .id(take.id)
                    }

                    Spacer().frame(height: bottomPadding)
                }
                .padding(.horizontal, Spacing.screen)
            }
            .onAppear {
                if let scrollTarget, takes.contains(where: { $0.id == scrollTarget }) {
                    proxy.scrollTo(scrollTarget, anchor: .center)
                    onScrolled()
                }
            }
            .onChange(of: scrollTarget) { _, target in
                if let target, takes.contains(where: { $0.id == target }) {
                    withAnimation {
                        proxy.scrollTo(target, anchor: .center)
                    }
                    onScrolled()
                }
            }
        }
    }
}

private struct TakeRowView: View {
    @Environment(\.semanticColors) private var colors

    let take: Take
    let isPlaying: Bool
    let selectionMode: Bool
    let selected: Bool
    let onTogglePlay: () -> Void
    let onToggleSelect: () -> Void
    let onOpenOptions: () -> Void

    var body: some View {
        TakeListItem(
            name: take.name,
            typeLabel: take.type.displayLabel,
            durationLabel: DurationFormat.mmss(take.durationMs),
            metaLine: SongFormatters.relativeTimeLabel(for: take.meta.createdAt),
            statusBadge: take.status.badgeLabel,
            isPlaying: isPlaying,
            selectionMode: selectionMode,
            selected: selected,
            onClick: selectionMode ? onToggleSelect : onTogglePlay,
            onPlay: selectionMode ? onToggleSelect : onTogglePlay
        ) {
            Button(action: onOpenOptions) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(colors.textSecondary)
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Options for \(take.name)")
        }
        .contextMenu {
            if !selectionMode {
                Button("Options", systemImage: "ellipsis.circle", action: onOpenOptions)
            }
        }
    }
}
