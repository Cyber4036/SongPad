import SongPadModel
import SwiftUI

/// UI model for a due or scheduled reminder row inside `RemindersSheet`.
public struct ReminderSheetItem: Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public let songId: String
    public let songTitle: String
    public let dueLabel: String
    public let isDue: Bool
    public let isRead: Bool
    public let presetLabel: String?
    public let takeId: String?
    public let takeTitle: String?

    public init(
        id: String,
        songId: String,
        songTitle: String,
        dueLabel: String,
        isDue: Bool,
        isRead: Bool = false,
        presetLabel: String? = nil,
        takeId: String? = nil,
        takeTitle: String? = nil
    ) {
        self.id = id
        self.songId = songId
        self.songTitle = songTitle
        self.dueLabel = dueLabel
        self.isDue = isDue
        self.isRead = isRead
        self.presetLabel = presetLabel
        self.takeId = takeId
        self.takeTitle = takeTitle
    }

    public init(
        from item: ReminderItem,
        songTitle: String,
        takeTitle: String? = nil,
        dueLabel: String
    ) {
        self.init(
            id: item.id,
            songId: item.targetSongId ?? "",
            songTitle: songTitle,
            dueLabel: dueLabel,
            isDue: item.isDue,
            isRead: item.isRead,
            presetLabel: item.preset?.label,
            takeId: item.targetTakeId,
            takeTitle: takeTitle
        )
    }
}

public struct ReminderPresetOption: Sendable, Equatable, Hashable, Identifiable {
    public var id: String { rawValue }
    public let rawValue: String
    public let label: String

    public init(rawValue: String, label: String) {
        self.rawValue = rawValue
        self.label = label
    }

    public init(preset: ReminderPreset) {
        self.rawValue = preset.rawValue
        self.label = preset.label
    }

    public static let defaults: [ReminderPresetOption] = ReminderPreset.allCases.map(ReminderPresetOption.init)
}

/// Bottom sheet displaying due, scheduled, and custom reminders with `Later today`, `Tomorrow`,
/// and `In 3 days` presets plus clear and mark-read actions.
public struct RemindersSheet: View {
    @Environment(\.semanticColors) private var colors
    @Environment(\.dismiss) private var dismiss

    private let dueReminders: [ReminderSheetItem]
    private let scheduledReminders: [ReminderSheetItem]
    private let presets: [ReminderPresetOption]
    private let onDismiss: (() -> Void)?
    private let onOpenReminder: (_ songId: String, _ takeId: String?) -> Void
    private let onClearReminder: (_ id: String) -> Void
    private let onMarkAllRead: (() -> Void)?
    private let onCreateCustomReminder: ((_ title: String, _ presetRawValue: String) -> Void)?

    @State private var showCreateForm = false
    @State private var draftName = ""
    @State private var selectedPresetID: String

    public init(
        dueReminders: [ReminderSheetItem],
        scheduledReminders: [ReminderSheetItem],
        presets: [ReminderPresetOption] = ReminderPresetOption.defaults,
        onDismiss: (() -> Void)? = nil,
        onOpenReminder: @escaping (_ songId: String, _ takeId: String?) -> Void,
        onClearReminder: @escaping (_ id: String) -> Void,
        onMarkAllRead: (() -> Void)? = nil,
        onCreateCustomReminder: ((_ title: String, _ presetRawValue: String) -> Void)? = nil
    ) {
        self.dueReminders = dueReminders
        self.scheduledReminders = scheduledReminders
        self.presets = presets
        self.onDismiss = onDismiss
        self.onOpenReminder = onOpenReminder
        self.onClearReminder = onClearReminder
        self.onMarkAllRead = onMarkAllRead
        self.onCreateCustomReminder = onCreateCustomReminder
        self._selectedPresetID = State(initialValue: presets.first?.rawValue ?? "")
    }

    private var hasAnyReminders: Bool {
        !dueReminders.isEmpty || !scheduledReminders.isEmpty
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                RemindersSheetHeader(
                    hasAnyReminders: hasAnyReminders,
                    onClose: {
                        onDismiss?()
                        dismiss()
                    }
                )

                if let onCreateCustomReminder, !presets.isEmpty {
                    if !showCreateForm {
                        SheetOptionRow(
                            label: "New reminder",
                            leadingSystemImage: "plus",
                            accent: true
                        ) {
                            showCreateForm = true
                        }
                    } else {
                        CreateReminderCard(
                            draftName: $draftName,
                            selectedPresetID: $selectedPresetID,
                            presets: presets,
                            onCancel: {
                                showCreateForm = false
                                draftName = ""
                            },
                            onSave: { trimmedTitle, presetRaw in
                                onCreateCustomReminder(trimmedTitle, presetRaw)
                                draftName = ""
                                showCreateForm = false
                            }
                        )
                    }
                }

                if !hasAnyReminders {
                    ReminderEmptyCard()
                } else {
                    if !dueReminders.isEmpty {
                        DueSectionHeader(onMarkAllRead: onMarkAllRead)
                        SheetOptionGroup {
                            ForEach(dueReminders) { item in
                                ReminderRow(
                                    item: item,
                                    showTopDivider: item.id != dueReminders.first?.id,
                                    onOpen: { onOpenReminder(item.songId, item.takeId) },
                                    onClear: { onClearReminder(item.id) }
                                )
                            }
                        }
                    }

                    if !scheduledReminders.isEmpty {
                        Text("Scheduled")
                            .font(SongPadFonts.body(size: 11.5, weight: .semibold, relativeTo: .caption2))
                            .tracking(0.6)
                            .foregroundStyle(colors.textSecondary)
                            .padding(.leading, 6)
                            .padding(.top, dueReminders.isEmpty ? 4 : 8)

                        SheetOptionGroup {
                            ForEach(scheduledReminders) { item in
                                ReminderRow(
                                    item: item,
                                    showTopDivider: item.id != scheduledReminders.first?.id,
                                    onOpen: { onOpenReminder(item.songId, item.takeId) },
                                    onClear: { onClearReminder(item.id) }
                                )
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, 16)
            .padding(.bottom, 26)
        }
        .background(colors.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Radii.sheet)
    }
}

private struct RemindersSheetHeader: View {
    @Environment(\.semanticColors) private var colors

    let hasAnyReminders: Bool
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Notifications & reminders")
                    .font(SongPadFonts.heading(size: 19, relativeTo: .title3))
                    .foregroundStyle(colors.text)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(colors.textSecondary)
                        .frame(width: 32, height: 32)
                        .background(colors.surface, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close reminders")
            }

            Text(
                hasAnyReminders
                    ? "Manage your reminders or add a custom one."
                    : "No reminders yet. Create a custom reminder or schedule one from any song or take."
            )
            .font(SongPadFonts.body(size: 12.5, relativeTo: .caption))
            .foregroundStyle(colors.text.opacity(0.60))
            .padding(.bottom, 4)
        }
    }
}

private struct CreateReminderCard: View {
    @Environment(\.semanticColors) private var colors

    @Binding var draftName: String
    @Binding var selectedPresetID: String
    let presets: [ReminderPresetOption]
    let onCancel: () -> Void
    let onSave: (String, String) -> Void

    private var canSave: Bool {
        !draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !selectedPresetID.isEmpty
    }

    var body: some View {
        SheetOptionGroup {
            VStack(alignment: .leading, spacing: 12) {
                Text("New reminder")
                    .font(SongPadFonts.heading(size: 15, relativeTo: .subheadline))
                    .foregroundStyle(colors.text)

                TextField("Reminder name (e.g. Finish bridge)", text: $draftName)
                    .font(SongPadFonts.bodyMedium)
                    .foregroundStyle(colors.text)
                    .tint(colors.accent)
                    .textInputAutocapitalization(.sentences)
                    .submitLabel(.done)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(colors.bg, in: RoundedRectangle(cornerRadius: Radii.md, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Radii.md, style: .continuous)
                            .strokeBorder(colors.divider, lineWidth: 1)
                    }

                VStack(alignment: .leading, spacing: 6) {
                    Text("When")
                        .font(SongPadFonts.body(size: 11.5, weight: .medium, relativeTo: .caption2))
                        .foregroundStyle(colors.textSecondary)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(presets) { preset in
                                FilterPill(
                                    preset.label,
                                    selected: selectedPresetID == preset.rawValue
                                ) {
                                    selectedPresetID = preset.rawValue
                                }
                            }
                        }
                    }
                }

                HStack(spacing: 8) {
                    Spacer()
                    SecondaryButton("Cancel", compact: true, action: onCancel)
                    PrimaryButton("Save", compact: true, enabled: canSave) {
                        let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty, !selectedPresetID.isEmpty else { return }
                        onSave(trimmed, selectedPresetID)
                    }
                }
            }
            .padding(.vertical, 12)
        }
    }
}

private struct DueSectionHeader: View {
    @Environment(\.semanticColors) private var colors

    let onMarkAllRead: (() -> Void)?

    var body: some View {
        HStack {
            Text("Due")
                .font(SongPadFonts.body(size: 11.5, weight: .semibold, relativeTo: .caption2))
                .tracking(0.6)
                .foregroundStyle(colors.accent)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let onMarkAllRead {
                Button(action: onMarkAllRead) {
                    Text("Mark read")
                        .font(SongPadFonts.body(size: 11, weight: .semibold, relativeTo: .caption2))
                        .foregroundStyle(colors.accent800)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(colors.accent100, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 6)
        .padding(.top, 4)
    }
}

private struct ReminderEmptyCard: View {
    @Environment(\.semanticColors) private var colors

    var body: some View {
        SheetOptionGroup {
            HStack(spacing: 12) {
                Image(systemName: "bell")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(colors.textSecondary)
                    .frame(width: 38, height: 38)
                    .background(colors.surfaceVariant, in: Circle())
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("All quiet")
                        .font(SongPadFonts.heading(size: 15, relativeTo: .subheadline))
                        .foregroundStyle(colors.text)
                    Text("Add a custom reminder above, or pick Later today, Tomorrow, or In 3 days from any song or take menu.")
                        .font(SongPadFonts.body(size: 12.5, relativeTo: .caption))
                        .foregroundStyle(colors.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 14)
        }
    }
}

private struct ReminderRow: View {
    @Environment(\.semanticColors) private var colors

    let item: ReminderSheetItem
    let showTopDivider: Bool
    let onOpen: () -> Void
    let onClear: () -> Void

    private var isStandalone: Bool {
        item.songId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && item.takeId == nil
    }

    private var primaryTitle: String {
        if let takeTitle = item.takeTitle, !takeTitle.isEmpty {
            return "\(item.songTitle) · \(takeTitle)"
        }
        return item.songTitle
    }

    private var secondaryLabel: String {
        let parts = [
            item.presetLabel,
            isStandalone ? "Custom reminder" : item.dueLabel,
        ].compactMap { $0 }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(spacing: 0) {
            if showTopDivider {
                Rectangle()
                    .fill(colors.divider.opacity(0.55))
                    .frame(height: 0.5)
                    .padding(.leading, 34)
            }

            HStack(spacing: 12) {
                Button(action: isStandalone ? onClear : onOpen) {
                    HStack(spacing: 12) {
                        Image(systemName: item.isDue ? "bell.badge" : "clock")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle((item.isDue && !item.isRead) ? colors.accent : colors.textSecondary)
                            .frame(width: 22)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(primaryTitle)
                                .font(SongPadFonts.body(size: 14, weight: .medium, relativeTo: .subheadline))
                                .foregroundStyle(colors.text)
                                .lineLimit(1)
                                .truncationMode(.tail)

                            Text(secondaryLabel)
                                .font(SongPadFonts.bodySmall)
                                .foregroundStyle((item.isDue && !item.isRead) ? colors.accent : colors.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button(action: onClear) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(colors.textSecondary)
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear reminder")
            }
        }
    }
}
