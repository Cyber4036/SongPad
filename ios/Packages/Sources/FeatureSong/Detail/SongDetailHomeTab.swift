import SongPadModel
import SongPadUI
import SwiftUI

internal struct SongDetailHomeTab: View {
    @Environment(\.semanticColors) private var colors
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    let song: Song
    let activity: [SongActivity]
    let activeSongReminder: ReminderItem?
    let hasNowPlaying: Bool
    let onToggleFavorite: () -> Void
    let onOpenReminderSheet: () -> Void
    let onRecord: () -> Void
    let onLaunchPiano: () -> Void
    let onLaunchLyrics: () -> Void
    let onSelectTab: (SongDetailTab) -> Void
    let onTogglePlayTake: (Take) -> Void
    let onOpenTakeOptions: (Take) -> Void
    let onOpenSectionOptions: (Section) -> Void
    let onOpenNoteOptions: (Note) -> Void

    private var isCompactLandscape: Bool {
        verticalSizeClass == .compact
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 9) {
                HomeBadgesAndQuickActionsCard(
                    song: song,
                    activeSongReminder: activeSongReminder,
                    onToggleFavorite: onToggleFavorite,
                    onOpenReminderSheet: onOpenReminderSheet,
                    onRecord: onRecord,
                    onLaunchPiano: onLaunchPiano,
                    onLaunchLyrics: onLaunchLyrics
                )

                Text("RECENT ACTIVITY")
                    .font(SongPadFonts.body(size: 11, weight: .bold, relativeTo: .caption2))
                    .tracking(1.0)
                    .foregroundStyle(colors.textTertiary)
                    .padding(.horizontal, 2)
                    .padding(.top, 6)
                    .padding(.bottom, 2)

                if activity.isEmpty {
                    Text("Empty song — hit Record or add a lyric section.")
                        .font(SongPadFonts.bodyMedium)
                        .foregroundStyle(colors.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                } else {
                    ForEach(activity) { item in
                        HomeActivityRow(
                            item: item,
                            onSelectTab: onSelectTab,
                            onTogglePlayTake: onTogglePlayTake,
                            onOpenTakeOptions: onOpenTakeOptions,
                            onOpenSectionOptions: onOpenSectionOptions,
                            onOpenNoteOptions: onOpenNoteOptions
                        )
                    }
                }

                Spacer().frame(height: isCompactLandscape ? 80 : (hasNowPlaying ? 156 : 112))
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, 4)
        }
    }
}

private struct HomeBadgesAndQuickActionsCard: View {
    @Environment(\.semanticColors) private var colors

    let song: Song
    let activeSongReminder: ReminderItem?
    let onToggleFavorite: () -> Void
    let onOpenReminderSheet: () -> Void
    let onRecord: () -> Void
    let onLaunchPiano: () -> Void
    let onLaunchLyrics: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                TagChip(song.status.chipLabel, tone: song.status.chipTone)

                Button(action: onToggleFavorite) {
                    TagChip(
                        song.isFavorite ? "Favorite" : "Favorite",
                        tone: song.isFavorite ? .accent : .neutral
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(song.isFavorite ? "Remove from favorites" : "Add to favorites")

                if let activeSongReminder {
                    TagChip(
                        activeSongReminder.preset?.label ?? "Reminder",
                        tone: .warning,
                        action: onOpenReminderSheet
                    )
                } else {
                    TagChip("Set reminder", tone: .outline, action: onOpenReminderSheet)
                }

                Spacer()
            }

            HStack(spacing: 8) {
                HomeQuickActionButton(
                    title: "Record",
                    systemImage: "mic.fill",
                    isPrimary: true,
                    action: onRecord
                )
                HomeQuickActionButton(
                    title: "Piano",
                    systemImage: "pianokeys",
                    isPrimary: false,
                    action: onLaunchPiano
                )
                HomeQuickActionButton(
                    title: "Lyrics",
                    systemImage: "text.alignleft",
                    isPrimary: false,
                    action: onLaunchLyrics
                )
            }
        }
        .padding(14)
        .background(colors.surface, in: RoundedRectangle(cornerRadius: Radii.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radii.card, style: .continuous)
                .strokeBorder(colors.divider, lineWidth: 1)
        }
    }
}

private struct HomeQuickActionButton: View {
    @Environment(\.semanticColors) private var colors

    let title: String
    let systemImage: String
    let isPrimary: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(SongPadFonts.body(size: 12.5, weight: .semibold, relativeTo: .caption))
                    .lineLimit(1)
            }
            .foregroundStyle(isPrimary ? colors.onAccent : colors.accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(isPrimary ? colors.record : colors.accent100, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct HomeActivityRow: View {
    @Environment(\.semanticColors) private var colors

    let item: SongActivity
    let onSelectTab: (SongDetailTab) -> Void
    let onTogglePlayTake: (Take) -> Void
    let onOpenTakeOptions: (Take) -> Void
    let onOpenSectionOptions: (Section) -> Void
    let onOpenNoteOptions: (Note) -> Void

    var body: some View {
        switch item {
        case .takeSaved(let take):
            ActivityFeedCard(
                badgeText: take.type.shortBadge,
                badgeBg: colors.accent100,
                badgeFg: colors.accent800,
                title: "\(take.name) · \(DurationFormat.mmss(take.durationMs))",
                subtitle: "\(take.type.displayLabel) · \(SongFormatters.relativeTimeLabel(for: take.meta.createdAt))",
                onClick: { onTogglePlayTake(take) },
                onMoreClick: { onOpenTakeOptions(take) }
            )

        case .sectionEdited(let section):
            let firstLine = section.bodyText
                .components(separatedBy: .newlines)
                .first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
                ?? "(empty)"
            ActivityFeedCard(
                badgeText: "LYR",
                badgeBg: colors.accent2_100,
                badgeFg: colors.accent2_800,
                title: section.displayLabel,
                subtitle: firstLine,
                onClick: { onSelectTab(.lyrics) },
                onMoreClick: { onOpenSectionOptions(section) }
            )

        case .noteAdded(let note):
            let title = note.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? (note.voiceTakeId != nil ? "Voice note" : "Photo note")
                : note.bodyText
            ActivityFeedCard(
                badgeText: "NTE",
                badgeBg: colors.neutral100,
                badgeFg: colors.neutral800,
                title: title,
                subtitle: "Note · \(SongFormatters.relativeTimeLabel(for: note.meta.updatedAt))",
                onClick: { onSelectTab(.notes) },
                onMoreClick: { onOpenNoteOptions(note) }
            )
        }
    }
}

private struct ActivityFeedCard: View {
    @Environment(\.semanticColors) private var colors

    let badgeText: String
    let badgeBg: Color
    let badgeFg: Color
    let title: String
    let subtitle: String
    let onClick: () -> Void
    let onMoreClick: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onClick) {
                HStack(spacing: 12) {
                    Text(badgeText)
                        .font(SongPadFonts.body(size: 10, weight: .bold, relativeTo: .caption2))
                        .foregroundStyle(badgeFg)
                        .frame(width: 32, height: 32)
                        .background(badgeBg, in: Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(SongPadFonts.body(size: 14, weight: .semibold, relativeTo: .subheadline))
                            .foregroundStyle(colors.text)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text(subtitle)
                            .font(SongPadFonts.body(size: 12, relativeTo: .caption))
                            .foregroundStyle(colors.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onMoreClick) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(colors.textSecondary)
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Options for \(title)")
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .background(colors.surface, in: RoundedRectangle(cornerRadius: Radii.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radii.card, style: .continuous)
                .strokeBorder(colors.divider, lineWidth: 1)
        }
    }
}
