import SongPadModel
import SongPadUI
import SwiftUI

public struct NudgesScreen: View {
    @Environment(\.semanticColors) private var colors

    @Bindable private var store: NudgesStore
    private let onOpenSong: (String) -> Void
    private let onOpenTake: (String) -> Void
    private let onOpenLibrary: () -> Void
    private let onRequestNotificationPermission: (() -> Void)?

    public init(
        store: NudgesStore,
        onOpenSong: @escaping (String) -> Void,
        onOpenTake: @escaping (String) -> Void,
        onOpenLibrary: @escaping () -> Void,
        onRequestNotificationPermission: (() -> Void)? = nil
    ) {
        self.store = store
        self.onOpenSong = onOpenSong
        self.onOpenTake = onOpenTake
        self.onOpenLibrary = onOpenLibrary
        self.onRequestNotificationPermission = onRequestNotificationPermission
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            EditorialHeader(
                title: "Reminders",
                kicker: "Your schedule",
                kickerColor: colors.accent2_800
            ) {
                EmptyView()
            }

            Text("Reminders you set from any song or take's options sheet. Delivered offline with no automatic prompts.")
                .font(SongPadFonts.body(size: 13, relativeTo: .callout))
                .foregroundStyle(colors.textSecondary)
                .padding(.horizontal, Spacing.screen)
                .padding(.bottom, Spacing.md)

            NudgesBodyContent(
                state: store.state,
                onOpenReminder: { reminder in
                    Task { await store.openReminder(reminder) }
                },
                onClearReminder: { reminderId in
                    Task { await store.clearReminder(reminderId) }
                }
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(colors.bg.ignoresSafeArea())
        .navigationTitle("Reminders")
        .navigationBarBackButtonHidden(true)
        .toolbarTitleDisplayMode(.inline)
        .modifier(HiddenNavBarTitleModifier())
        .task {
            store.start()
        }
        .onChange(of: store.pendingNavigation) { _, nav in
            guard let nav else { return }
            store.consumeNavigation()
            switch nav {
            case .song(let songId):
                onOpenSong(songId)
            case .take(let takeId):
                onOpenTake(takeId)
            case .library:
                onOpenLibrary()
            case .requestNotificationPermission:
                onRequestNotificationPermission?()
            }
        }
        .confirmationDialog(
            "That one's gone",
            isPresented: $store.isShowingTargetUnavailable,
            titleVisibility: .visible
        ) {
            Button("Open library") {
                store.dismissUnavailable(goToLibrary: true)
            }
            Button("Cancel", role: .cancel) {
                store.dismissUnavailable(goToLibrary: false)
            }
        } message: {
            Text("The song or take this reminder pointed to was deleted.")
        }
    }
}

private struct HiddenNavBarTitleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.toolbar(removing: .title)
        } else {
            content
        }
    }
}

private struct NudgesBodyContent: View {
    @Environment(\.semanticColors) private var colors

    let state: NudgesState
    let onOpenReminder: (ReminderItem) -> Void
    let onClearReminder: (String) -> Void

    var body: some View {
        switch state {
        case .loading:
            Spacer()
        case .empty:
            EmptyState(
                systemImage: "bell",
                title: "No reminders yet",
                body: "Open a song or take's options sheet and choose Set reminder to revisit it later."
            )
        case .active(_, let notificationsGranted, let summary):
            VStack(alignment: .leading, spacing: Spacing.sm) {
                if !notificationsGranted {
                    Text("Notifications are off, so reminders only appear here. Turn them on in Settings to get lock screen alerts.")
                        .font(SongPadFonts.bodySmall)
                        .foregroundStyle(colors.textSecondary)
                        .padding(.horizontal, Spacing.screen)
                }
                ReminderListView(
                    summary: summary,
                    onOpenReminder: onOpenReminder,
                    onClearReminder: onClearReminder
                )
            }
        case .disabled(_, let summary):
            if summary.reminders.isEmpty {
                EmptyState(
                    systemImage: "bell",
                    title: "No reminders yet",
                    body: "Open a song or take's options sheet and choose Set reminder to revisit it later."
                )
            } else {
                ReminderListView(
                    summary: summary,
                    onOpenReminder: onOpenReminder,
                    onClearReminder: onClearReminder
                )
            }
        case .targetUnavailable(_, _, let summary):
            ReminderListView(
                summary: summary,
                onOpenReminder: onOpenReminder,
                onClearReminder: onClearReminder
            )
        }
    }
}

private struct ReminderListView: View {
    @Environment(\.semanticColors) private var colors

    let summary: ReminderSummary
    let onOpenReminder: (ReminderItem) -> Void
    let onClearReminder: (String) -> Void

    var body: some View {
        let due = summary.dueReminders
        let scheduled = summary.scheduledReminders

        if due.isEmpty && scheduled.isEmpty {
            EmptyState(
                systemImage: "bell",
                title: "No reminders yet",
                body: "Open a song or take's options sheet and choose Set reminder to revisit it later."
            )
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Spacing.cardGap) {
                    if !due.isEmpty {
                        Text("Due")
                            .font(SongPadFonts.labelMedium)
                            .foregroundStyle(colors.accent800)
                            .padding(.top, 4)
                            .accessibilityAddTraits(.isHeader)

                        ForEach(due) { reminder in
                            ReminderCard(
                                item: reminder,
                                onOpen: { onOpenReminder(reminder) },
                                onClear: { onClearReminder(reminder.id) }
                            )
                        }
                    }

                    if !scheduled.isEmpty {
                        Text("Scheduled")
                            .font(SongPadFonts.labelMedium)
                            .foregroundStyle(colors.textSecondary)
                            .padding(.top, due.isEmpty ? 4 : 10)
                            .accessibilityAddTraits(.isHeader)

                        ForEach(scheduled) { reminder in
                            ReminderCard(
                                item: reminder,
                                onOpen: { onOpenReminder(reminder) },
                                onClear: { onClearReminder(reminder.id) }
                            )
                        }
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.top, 4)
                .padding(.bottom, 96)
            }
        }
    }
}

private struct ReminderCard: View {
    @Environment(\.semanticColors) private var colors

    let item: ReminderItem
    let onOpen: () -> Void
    let onClear: () -> Void

    private var dueLabel: String {
        Self.formatDueLabel(dueAtMillis: item.dueAtMillis, isDue: item.isDue)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: onOpen) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "bell")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(colors.accent800)
                        .frame(width: 34, height: 34)
                        .background(colors.accent100, in: Circle())
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title)
                            .font(SongPadFonts.heading(size: 15, relativeTo: .subheadline))
                            .foregroundStyle(colors.text)
                            .multilineTextAlignment(.leading)

                        Text(item.body)
                            .font(SongPadFonts.body(size: 13, relativeTo: .footnote))
                            .foregroundStyle(colors.textSecondary)
                            .multilineTextAlignment(.leading)

                        Text(dueLabel)
                            .font(SongPadFonts.labelSmall)
                            .foregroundStyle((item.isDue && !item.isRead) ? colors.accent800 : colors.textTertiary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .trailing, spacing: 4) {
                if !item.isRead && item.isDue {
                    Circle()
                        .fill(colors.accent)
                        .frame(width: 8, height: 8)
                        .padding(.top, 6)
                        .accessibilityLabel("Unread due reminder")
                }
                if !item.isRead {
                    Button("Clear", action: onClear)
                        .font(SongPadFonts.labelSmall)
                        .foregroundStyle(colors.textSecondary)
                        .buttonStyle(.plain)
                        .frame(minHeight: 32)
                }
            }
        }
        .padding(18)
        .background(colors.surface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(colors.divider, lineWidth: 1)
        }
    }

    private static func formatDueLabel(dueAtMillis: Int64, isDue: Bool) -> String {
        let nowMillis = Int64(Date().timeIntervalSince1970 * 1000.0)
        let diffMs = dueAtMillis - nowMillis
        let absHours = abs(diffMs) / 3_600_000
        let absDays = absHours / 24
        if isDue {
            if absHours < 1 { return "Due now" }
            if absHours < 24 { return "Due today" }
            if absDays == 1 { return "Due yesterday" }
            if absDays < 7 { return "Due \(absDays)d ago" }
            let date = Date(timeIntervalSince1970: TimeInterval(dueAtMillis) / 1000.0)
            return "Due \(date.formatted(date: .abbreviated, time: .omitted))"
        }
        if absHours < 1 { return "Later today" }
        if absHours < 24 { return "In \(absHours)h" }
        if absDays == 1 { return "Tomorrow" }
        let date = Date(timeIntervalSince1970: TimeInterval(dueAtMillis) / 1000.0)
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}
