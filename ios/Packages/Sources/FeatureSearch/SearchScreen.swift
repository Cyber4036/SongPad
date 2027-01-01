import SongPadModel
import SongPadUI
import SwiftUI

public struct SearchScreen: View {
    @Environment(\.semanticColors) private var colors
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @Bindable private var store: SearchStore
    private let songId: String?
    private let onBack: () -> Void
    private let onOpenSong: (String) -> Void
    private let onOpenLyrics: (_ songId: String, _ sectionId: String) -> Void
    private let onOpenStandaloneLyrics: (_ documentId: String) -> Void
    private let onOpenNotes: (_ songId: String, _ noteId: String) -> Void
    private let onOpenTakes: (_ songId: String, _ takeId: String) -> Void

    public init(
        store: SearchStore,
        songId: String? = nil,
        onBack: @escaping () -> Void,
        onOpenSong: @escaping (String) -> Void,
        onOpenLyrics: @escaping (_ songId: String, _ sectionId: String) -> Void,
        onOpenStandaloneLyrics: @escaping (_ documentId: String) -> Void = { _ in },
        onOpenNotes: @escaping (_ songId: String, _ noteId: String) -> Void,
        onOpenTakes: @escaping (_ songId: String, _ takeId: String) -> Void
    ) {
        self.store = store
        self.songId = songId
        self.onBack = onBack
        self.onOpenSong = onOpenSong
        self.onOpenLyrics = onOpenLyrics
        self.onOpenStandaloneLyrics = onOpenStandaloneLyrics
        self.onOpenNotes = onOpenNotes
        self.onOpenTakes = onOpenTakes
    }

    private var isCompactLandscape: Bool {
        verticalSizeClass == .compact
    }

    private var navigationTitleText: String {
        songId == nil ? "Search" : "Search in song"
    }

    public var body: some View {
        VStack(spacing: 0) {
            SearchHeaderView(
                title: navigationTitleText,
                placeholder: songId == nil ? "Lyrics, notes, takes, songs…" : "Search in song…",
                isCompactLandscape: isCompactLandscape,
                query: $store.queryText,
                onBack: onBack
            )

            SearchBodyView(
                state: store.state,
                filter: store.filter,
                onSelectFilter: store.setFilter,
                onOpenSong: onOpenSong,
                onOpenLyrics: onOpenLyrics,
                onOpenStandaloneLyrics: onOpenStandaloneLyrics,
                onOpenNotes: onOpenNotes,
                onOpenTakes: onOpenTakes
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(colors.bg.ignoresSafeArea())
        .navigationTitle(navigationTitleText)
        .navigationBarBackButtonHidden(true)
        .modifier(HiddenSystemNavigationTitleModifier())
        .task(id: songId) {
            store.bind(songId: songId)
        }
    }
}

private struct HiddenSystemNavigationTitleModifier: ViewModifier {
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

private struct SearchHeaderView: View {
    let title: String
    let placeholder: String
    let isCompactLandscape: Bool
    @Binding var query: String
    let onBack: () -> Void

    var body: some View {
        if isCompactLandscape {
            HStack(spacing: Spacing.sm) {
                IconAction(
                    systemImage: "chevron.left",
                    accessibilityLabel: "Back",
                    style: .outlined,
                    action: onBack
                )
                PillSearchBar(
                    query: $query,
                    placeholder: placeholder,
                    autoFocus: true
                )
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, 6)
        } else {
            VStack(spacing: Spacing.xs) {
                SongPadTopBar(title: title, onBack: onBack)
                PillSearchBar(
                    query: $query,
                    placeholder: placeholder,
                    autoFocus: true
                )
                .padding(.horizontal, Spacing.screen)
                .padding(.bottom, Spacing.xs)
            }
        }
    }
}

private struct SearchBodyView: View {
    @Environment(\.semanticColors) private var colors

    let state: SearchState
    let filter: SearchFilter
    let onSelectFilter: (SearchFilter) -> Void
    let onOpenSong: (String) -> Void
    let onOpenLyrics: (_ songId: String, _ sectionId: String) -> Void
    let onOpenStandaloneLyrics: (_ documentId: String) -> Void
    let onOpenNotes: (_ songId: String, _ noteId: String) -> Void
    let onOpenTakes: (_ songId: String, _ takeId: String) -> Void

    var body: some View {
        switch state {
        case .idle(let query):
            if query.isEmpty {
                EmptyState(
                    systemImage: "text.alignleft",
                    title: "Search everything",
                    body: "Words in lyrics, notes, take names and song names. Diacritics and case don't matter."
                )
            } else {
                EmptyState(
                    systemImage: "magnifyingglass",
                    title: "Keep typing…",
                    body: "Enter at least 2 characters to search."
                )
            }

        case .searching:
            VStack {
                HStack {
                    Text("Searching…")
                        .font(SongPadFonts.bodyMedium)
                        .foregroundStyle(colors.textSecondary)
                        .padding(Spacing.screen)
                    Spacer()
                }
                Spacer()
            }

        case .noResults(let query):
            EmptyState(
                systemImage: "text.alignleft",
                title: "No matches for \"\(query)\"",
                body: "Try a shorter word or a different spelling."
            )

        case .failed(_, let message):
            EmptyState(
                systemImage: "exclamationmark.triangle",
                title: "Search hit a snag",
                body: message
            )

        case .results(_, let results):
            SearchResultsContentView(
                results: results,
                filter: filter,
                onSelectFilter: onSelectFilter,
                onOpenSong: onOpenSong,
                onOpenLyrics: onOpenLyrics,
                onOpenStandaloneLyrics: onOpenStandaloneLyrics,
                onOpenNotes: onOpenNotes,
                onOpenTakes: onOpenTakes
            )
        }
    }
}

private struct SearchResultsContentView: View {
    @Environment(\.semanticColors) private var colors

    let results: SearchResults
    let filter: SearchFilter
    let onSelectFilter: (SearchFilter) -> Void
    let onOpenSong: (String) -> Void
    let onOpenLyrics: (_ songId: String, _ sectionId: String) -> Void
    let onOpenStandaloneLyrics: (_ documentId: String) -> Void
    let onOpenNotes: (_ songId: String, _ noteId: String) -> Void
    let onOpenTakes: (_ songId: String, _ takeId: String) -> Void

    private var showSongs: Bool {
        !results.songs.isEmpty && (filter == .all || filter == .songs)
    }

    private var showLyrics: Bool {
        !results.lyrics.isEmpty && (filter == .all || filter == .lyrics)
    }

    private var showNotes: Bool {
        !results.notes.isEmpty && (filter == .all || filter == .notes)
    }

    private var showTakes: Bool {
        !results.takes.isEmpty && (filter == .all || filter == .takes)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.sm) {
                    ForEach(SearchFilter.allCases) { item in
                        FilterPill(item.label, selected: filter == item) {
                            onSelectFilter(item)
                        }
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.sm)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if showSongs {
                        SectionHeader("Songs")
                            .padding(.horizontal, Spacing.screen)
                        ForEach(results.songs) { match in
                            SearchResultRow(
                                title: match.name,
                                snippet: SnippetHighlight.annotate(match.snippet, highlight: colors.accent)
                            ) {
                                onOpenSong(match.songId)
                            }
                        }
                    }

                    if showLyrics {
                        SectionHeader("Lyrics")
                            .padding(.horizontal, Spacing.screen)
                        ForEach(results.lyrics) { match in
                            SearchResultRow(
                                title: match.label,
                                snippet: SnippetHighlight.annotate(match.snippet, highlight: colors.accent)
                            ) {
                                if !match.songId.isEmpty {
                                    onOpenLyrics(match.songId, match.sectionId)
                                } else if !match.documentId.isEmpty {
                                    onOpenStandaloneLyrics(match.documentId)
                                }
                            }
                        }
                    }

                    if showNotes {
                        SectionHeader("Notes")
                            .padding(.horizontal, Spacing.screen)
                        ForEach(results.notes) { match in
                            SearchResultRow(
                                title: "Note",
                                snippet: SnippetHighlight.annotate(match.snippet, highlight: colors.accent)
                            ) {
                                onOpenNotes(match.songId, match.noteId)
                            }
                        }
                    }

                    if showTakes {
                        SectionHeader("Takes")
                            .padding(.horizontal, Spacing.screen)
                        ForEach(results.takes) { match in
                            SearchResultRow(
                                title: match.name,
                                snippet: SnippetHighlight.annotate(match.snippet, highlight: colors.accent)
                            ) {
                                if let sid = match.songId {
                                    onOpenTakes(sid, match.takeId)
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, Spacing.xxxl)
            }
        }
    }
}

private struct SearchResultRow: View {
    @Environment(\.semanticColors) private var colors

    let title: String
    let snippet: AttributedString
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(SongPadFonts.body(size: 14, weight: .semibold, relativeTo: .subheadline))
                    .foregroundStyle(colors.text)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(snippet)
                    .font(SongPadFonts.bodyMedium)
                    .foregroundStyle(colors.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
