import SwiftUI

/// Song card row for the Library list.
public struct SongListItem: View {
    @Environment(\.semanticColors) private var colors

    private let name: String
    private let statusLabel: String?
    private let metaLine: String
    private let isFavorite: Bool
    private let takeLabel: String?
    private let lyricLabel: String?
    private let statusTone: TagTone
    private let onClick: () -> Void
    private let onToggleFavorite: () -> Void
    private let onMoreClick: (() -> Void)?

    public init(
        name: String,
        statusLabel: String?,
        metaLine: String,
        isFavorite: Bool,
        takeLabel: String? = nil,
        lyricLabel: String? = nil,
        statusTone: TagTone = .accent2,
        onClick: @escaping () -> Void,
        onToggleFavorite: @escaping () -> Void,
        onMoreClick: (() -> Void)? = nil
    ) {
        self.name = name
        self.statusLabel = statusLabel
        self.metaLine = metaLine
        self.isFavorite = isFavorite
        self.takeLabel = takeLabel
        self.lyricLabel = lyricLabel
        self.statusTone = statusTone
        self.onClick = onClick
        self.onToggleFavorite = onToggleFavorite
        self.onMoreClick = onMoreClick
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Button(action: onClick) {
                    Text(name)
                        .font(SongPadFonts.heading(size: 17, relativeTo: .headline))
                        .foregroundStyle(colors.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button(action: onToggleFavorite) {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(isFavorite ? colors.accent : colors.text.opacity(0.40))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isFavorite ? "Remove \(name) from favorites" : "Add \(name) to favorites")

                if let onMoreClick {
                    Button(action: onMoreClick) {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(colors.text.opacity(0.55))
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("More options for \(name)")
                }
            }

            Button(action: onClick) {
                HStack(spacing: Spacing.sm) {
                    HStack(spacing: 6) {
                        if let takeLabel { TagChip(takeLabel, tone: .neutral) }
                        if let lyricLabel { TagChip(lyricLabel, tone: .neutral) }
                        if let statusLabel { TagChip(statusLabel, tone: statusTone) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Text(metaLine)
                        .font(SongPadFonts.body(size: 11, relativeTo: .caption2))
                        .foregroundStyle(colors.text.opacity(0.50))
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(colors.surface, in: RoundedRectangle(cornerRadius: Radii.lg, style: .continuous))
        .shadow(color: colors.text.opacity(colors.isDark ? 0 : 0.06), radius: 5, x: 0, y: 2)
        .contextMenu {
            if let onMoreClick {
                Button("Options", systemImage: "ellipsis.circle", action: onMoreClick)
            }
        }
    }
}

/// Warm accent container for unassigned takes at the top of the Library.
public struct UnfiledTakesContainer<HeaderAction: View, Content: View>: View {
    @Environment(\.semanticColors) private var colors

    @ViewBuilder private let headerAction: HeaderAction
    @ViewBuilder private let content: Content

    public init(
        @ViewBuilder headerAction: () -> HeaderAction,
        @ViewBuilder content: () -> Content
    ) {
        self.headerAction = headerAction()
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("UNFILED — NICE CATCH")
                    .font(SongPadFonts.body(size: 10.5, weight: .semibold, relativeTo: .caption2))
                    .tracking(1.1)
                    .foregroundStyle(colors.accent800)
                Spacer()
                headerAction
            }
            content
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.accent100, in: RoundedRectangle(cornerRadius: Radii.card, style: .continuous))
        .shadow(color: colors.text.opacity(colors.isDark ? 0 : 0.04), radius: 3, x: 0, y: 1)
    }
}

public extension UnfiledTakesContainer where HeaderAction == EmptyView {
    init(@ViewBuilder content: () -> Content) {
        self.init(headerAction: { EmptyView() }, content: content)
    }
}

/// Unfiled take row supporting inline playback and multi-select mode.
public struct UnfiledTakeRow: View {
    @Environment(\.semanticColors) private var colors

    private let name: String
    private let metaLine: String
    private let isPlaying: Bool
    private let selectionMode: Bool
    private let selected: Bool
    private let onPlayPause: () -> Void
    private let onAssignToSong: () -> Void
    private let onMoreClick: (() -> Void)?
    private let onSelect: () -> Void

    public init(
        name: String,
        metaLine: String,
        isPlaying: Bool,
        selectionMode: Bool = false,
        selected: Bool = false,
        onPlayPause: @escaping () -> Void,
        onAssignToSong: @escaping () -> Void,
        onMoreClick: (() -> Void)? = nil,
        onSelect: (() -> Void)? = nil
    ) {
        self.name = name
        self.metaLine = metaLine
        self.isPlaying = isPlaying
        self.selectionMode = selectionMode
        self.selected = selected
        self.onPlayPause = onPlayPause
        self.onAssignToSong = onAssignToSong
        self.onMoreClick = onMoreClick
        self.onSelect = onSelect ?? onPlayPause
    }

    public var body: some View {
        HStack(spacing: 8) {
            if selectionMode {
                Button(action: onSelect) {
                    HStack(spacing: 8) {
                        SelectionCircleIndicator(selected: selected, size: 28)
                        labelStack
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(selected ? "Selected \(name)" : "Select \(name)")
            } else {
                Button(action: onPlayPause) {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(colors.bg)
                        .frame(width: 32, height: 32)
                        .background(colors.accent, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "Pause \(name)" : "Play \(name)")

                Button(action: onPlayPause) {
                    labelStack
                }
                .buttonStyle(.plain)

                TonalAddToSongPill(action: onAssignToSong)

                if let onMoreClick {
                    Button(action: onMoreClick) {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(colors.text.opacity(0.65))
                            .frame(width: 32, height: 32)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Options for \(name)")
                }
            }
        }
        .padding(.horizontal, selectionMode ? 8 : 0)
        .padding(.vertical, selectionMode ? 6 : 0)
        .frame(minHeight: selectionMode ? 48 : nil)
        .background(
            (selectionMode && selected) ? colors.surface : .clear,
            in: RoundedRectangle(cornerRadius: Radii.md, style: .continuous)
        )
        .overlay {
            if selectionMode {
                RoundedRectangle(cornerRadius: Radii.md, style: .continuous)
                    .strokeBorder(
                        selected ? colors.accent : colors.accent.opacity(0.28),
                        lineWidth: selected ? 1.5 : 1
                    )
            }
        }
    }

    private var labelStack: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name)
                .font(SongPadFonts.heading(size: 15, relativeTo: .subheadline))
                .foregroundStyle(colors.text)
                .lineLimit(1)
                .truncationMode(.tail)
            Text(metaLine)
                .font(SongPadFonts.body(size: 11, relativeTo: .caption2))
                .foregroundStyle(colors.text.opacity(0.60))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }
}

/// Unfiled standalone lyrics row.
public struct UnfiledLyricsRow: View {
    @Environment(\.semanticColors) private var colors

    private let name: String
    private let metaLine: String
    private let onClick: () -> Void
    private let onAssignToSong: () -> Void
    private let onMoreClick: (() -> Void)?

    public init(
        name: String,
        metaLine: String,
        onClick: @escaping () -> Void,
        onAssignToSong: @escaping () -> Void,
        onMoreClick: (() -> Void)? = nil
    ) {
        self.name = name
        self.metaLine = metaLine
        self.onClick = onClick
        self.onAssignToSong = onAssignToSong
        self.onMoreClick = onMoreClick
    }

    public var body: some View {
        HStack(spacing: 8) {
            Button(action: onClick) {
                HStack(spacing: 8) {
                    Image(systemName: "text.alignleft")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(colors.bg)
                        .frame(width: 32, height: 32)
                        .background(colors.accent2, in: Circle())

                    VStack(alignment: .leading, spacing: 1) {
                        Text(name)
                            .font(SongPadFonts.heading(size: 15, relativeTo: .subheadline))
                            .foregroundStyle(colors.text)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text(metaLine)
                            .font(SongPadFonts.body(size: 11, relativeTo: .caption2))
                            .foregroundStyle(colors.text.opacity(0.60))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(name)")

            TonalAddToSongPill(action: onAssignToSong)

            if let onMoreClick {
                Button(action: onMoreClick) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(colors.text.opacity(0.65))
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Options for \(name)")
            }
        }
    }
}

/// Take list card item inside Song Detail.
public struct TakeListItem<Trailing: View>: View {
    @Environment(\.semanticColors) private var colors

    private let name: String
    private let typeLabel: String
    private let durationLabel: String
    private let metaLine: String
    private let statusBadge: String?
    private let isPlaying: Bool
    private let selectionMode: Bool
    private let selected: Bool
    private let onClick: () -> Void
    private let onPlay: () -> Void
    @ViewBuilder private let trailing: Trailing

    public init(
        name: String,
        typeLabel: String,
        durationLabel: String,
        metaLine: String,
        statusBadge: String? = nil,
        isPlaying: Bool,
        selectionMode: Bool = false,
        selected: Bool = false,
        onClick: @escaping () -> Void,
        onPlay: @escaping () -> Void,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.name = name
        self.typeLabel = typeLabel
        self.durationLabel = durationLabel
        self.metaLine = metaLine
        self.statusBadge = statusBadge
        self.isPlaying = isPlaying
        self.selectionMode = selectionMode
        self.selected = selected
        self.onClick = onClick
        self.onPlay = onPlay
        self.trailing = trailing()
    }

    private var cardBackground: Color {
        if selectionMode && selected { return colors.accent100 }
        if !selectionMode && isPlaying { return colors.accent100 }
        return colors.surface
    }

    private var typeTone: TagTone {
        if typeLabel.contains("Voice") && typeLabel.contains("Piano") { return .outline }
        if typeLabel.contains("Piano") { return .accent2 }
        return .accent
    }

    public var body: some View {
        HStack(spacing: 11) {
            if selectionMode {
                Button(action: onClick) {
                    SelectionCircleIndicator(selected: selected, size: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(selected ? "Selected \(name)" : "Select \(name)")
            } else {
                Button(action: onPlay) {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(colors.bg)
                        .frame(width: 34, height: 34)
                        .background(colors.accent, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "Pause \(name)" : "Play \(name)")
            }

            Button(action: onClick) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(SongPadFonts.body(size: 14, weight: .medium, relativeTo: .subheadline))
                        .foregroundStyle(colors.text)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    HStack(spacing: 6) {
                        Text("\(durationLabel) · \(metaLine)")
                            .font(SongPadFonts.body(size: 11.5, relativeTo: .caption2))
                            .foregroundStyle(colors.text.opacity(0.60))
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if let statusBadge {
                            TagChip(statusBadge, tone: .warning)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            TagChip(typeLabel, tone: typeTone)

            if !selectionMode {
                trailing
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .frame(minHeight: 60)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: Radii.card, style: .continuous))
        .overlay {
            if selectionMode {
                RoundedRectangle(cornerRadius: Radii.card, style: .continuous)
                    .strokeBorder(selected ? colors.accent : colors.divider, lineWidth: selected ? 1.5 : 1)
            }
        }
    }
}

public extension TakeListItem where Trailing == EmptyView {
    init(
        name: String,
        typeLabel: String,
        durationLabel: String,
        metaLine: String,
        statusBadge: String? = nil,
        isPlaying: Bool,
        selectionMode: Bool = false,
        selected: Bool = false,
        onClick: @escaping () -> Void,
        onPlay: @escaping () -> Void
    ) {
        self.init(
            name: name,
            typeLabel: typeLabel,
            durationLabel: durationLabel,
            metaLine: metaLine,
            statusBadge: statusBadge,
            isPlaying: isPlaying,
            selectionMode: selectionMode,
            selected: selected,
            onClick: onClick,
            onPlay: onPlay
        ) {
            EmptyView()
        }
    }
}

private struct SelectionCircleIndicator: View {
    @Environment(\.semanticColors) private var colors

    let selected: Bool
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(selected ? colors.accent : .clear)
            if !selected {
                Circle()
                    .strokeBorder(colors.textTertiary, lineWidth: 1.5)
            }
            if selected {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.45, weight: .bold))
                    .foregroundStyle(colors.onAccent)
            }
        }
        .frame(width: size, height: size)
    }
}

private struct TonalAddToSongPill: View {
    @Environment(\.semanticColors) private var colors

    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("Add to a song")
                .font(SongPadFonts.body(size: 11.5, weight: .semibold, relativeTo: .caption2))
                .foregroundStyle(colors.text)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .frame(minHeight: 32)
                .background(
                    colors.surface.opacity(colors.isDark ? 0.72 : 0.88),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }
}
