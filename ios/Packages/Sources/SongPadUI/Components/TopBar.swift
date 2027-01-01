import SwiftUI

/// Top-left back/close button, Caprasimo title, and trailing actions.
public struct SongPadTopBar<Actions: View>: View {
    @Environment(\.semanticColors) private var colors
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private let title: String?
    private let onBack: (() -> Void)?
    private let backAccessibilityLabel: String
    private let useCloseIcon: Bool
    private let centeredTitle: Bool
    @ViewBuilder private let actions: Actions

    public init(
        title: String? = nil,
        onBack: (() -> Void)? = nil,
        backAccessibilityLabel: String = "Back",
        useCloseIcon: Bool = false,
        centeredTitle: Bool = false,
        @ViewBuilder actions: () -> Actions
    ) {
        self.title = title
        self.onBack = onBack
        self.backAccessibilityLabel = backAccessibilityLabel
        self.useCloseIcon = useCloseIcon
        self.centeredTitle = centeredTitle
        self.actions = actions()
    }

    private var isCompactHeight: Bool {
        verticalSizeClass == .compact
    }

    public var body: some View {
        if centeredTitle {
            ZStack {
                HStack(spacing: 6) {
                    if let onBack {
                        Button(action: onBack) {
                            Image(systemName: useCloseIcon ? "xmark" : "chevron.left")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(colors.text)
                                .frame(width: 40, height: 40)
                                .background(colors.surface, in: Circle())
                                .shadow(
                                    color: colors.text.opacity(colors.isDark ? 0 : 0.08),
                                    radius: 4,
                                    x: 0,
                                    y: 2
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(backAccessibilityLabel)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        actions
                    }
                }

                if let title {
                    Text(title)
                        .font(SongPadFonts.headlineSmall)
                        .foregroundStyle(colors.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.horizontal, 52)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, isCompactHeight ? 6 : 12)
        } else {
            HStack(spacing: Spacing.xs) {
                if let onBack {
                    IconAction(
                        systemImage: useCloseIcon ? "xmark" : "chevron.left",
                        accessibilityLabel: backAccessibilityLabel,
                        style: .outlined,
                        action: onBack
                    )
                }

                if let title {
                    Text(title)
                        .font(SongPadFonts.headlineSmall)
                        .foregroundStyle(colors.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, onBack == nil ? 6 : Spacing.xs)
                        .accessibilityAddTraits(.isHeader)
                } else {
                    Spacer()
                }

                HStack(spacing: 6) {
                    actions
                }
            }
            .padding(.leading, Spacing.screen - 6)
            .padding(.trailing, Spacing.screen - 6)
            .padding(.top, isCompactHeight ? 6 : 12)
            .padding(.bottom, isCompactHeight ? 4 : 6)
        }
    }
}

public extension SongPadTopBar where Actions == EmptyView {
    init(
        title: String? = nil,
        onBack: (() -> Void)? = nil,
        backAccessibilityLabel: String = "Back",
        useCloseIcon: Bool = false,
        centeredTitle: Bool = false
    ) {
        self.init(
            title: title,
            onBack: onBack,
            backAccessibilityLabel: backAccessibilityLabel,
            useCloseIcon: useCloseIcon,
            centeredTitle: centeredTitle
        ) {
            EmptyView()
        }
    }
}

/// Editorial screen header with Caprasimo display heading, optional tracked kicker, and trailing actions.
public struct EditorialHeader<Leading: View, Actions: View>: View {
    @Environment(\.semanticColors) private var colors

    private let title: String
    private let kicker: String?
    private let kickerColor: Color?
    @ViewBuilder private let leading: Leading
    @ViewBuilder private let actions: Actions

    public init(
        title: String,
        kicker: String? = nil,
        kickerColor: Color? = nil,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder actions: () -> Actions
    ) {
        self.title = title
        self.kicker = kicker
        self.kickerColor = kickerColor
        self.leading = leading()
        self.actions = actions()
    }

    public var body: some View {
        HStack(spacing: 12) {
            leading
            VStack(alignment: .leading, spacing: 2) {
                if let kicker, !kicker.isEmpty {
                    Text(kicker.uppercased())
                        .font(SongPadFonts.body(size: 10.5, weight: .semibold, relativeTo: .caption2))
                        .tracking(1.2)
                        .foregroundStyle(kickerColor ?? colors.accent)
                }
                Text(title)
                    .font(SongPadFonts.heading(size: 25, relativeTo: .title2))
                    .foregroundStyle(colors.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                actions
            }
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.top, 18)
        .padding(.bottom, 10)
    }
}

public extension EditorialHeader where Leading == EmptyView {
    init(
        title: String,
        kicker: String? = nil,
        kickerColor: Color? = nil,
        @ViewBuilder actions: () -> Actions
    ) {
        self.init(
            title: title,
            kicker: kicker,
            kickerColor: kickerColor,
            leading: { EmptyView() },
            actions: actions
        )
    }
}

/// Paired split-pill (`Search | Bell•`) beside a circular `Settings` icon button.
public struct HeaderActionCluster: View {
    @Environment(\.semanticColors) private var colors

    private let onSearchClick: () -> Void
    private let onRemindersClick: () -> Void
    private let onSettingsClick: () -> Void
    private let hasUnreadReminders: Bool
    private let searchActive: Bool

    public init(
        onSearchClick: @escaping () -> Void,
        onRemindersClick: @escaping () -> Void,
        onSettingsClick: @escaping () -> Void,
        hasUnreadReminders: Bool = false,
        searchActive: Bool = false
    ) {
        self.onSearchClick = onSearchClick
        self.onRemindersClick = onRemindersClick
        self.onSettingsClick = onSettingsClick
        self.hasUnreadReminders = hasUnreadReminders
        self.searchActive = searchActive
    }

    public var body: some View {
        let searchBg = searchActive ? colors.accent100 : colors.surface
        let searchTint = searchActive ? colors.accent800 : colors.text
        let shadowOpacity = colors.isDark ? 0.0 : 0.08

        HStack(spacing: Spacing.sm) {
            HStack(spacing: 3) {
                Button(action: onSearchClick) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(searchTint)
                        .frame(width: 44, height: 40)
                        .background(
                            searchBg,
                            in: UnevenRoundedRectangle(
                                topLeadingRadius: Radii.pill,
                                bottomLeadingRadius: Radii.pill,
                                bottomTrailingRadius: 11,
                                topTrailingRadius: 11,
                                style: .continuous
                            )
                        )
                        .shadow(color: colors.text.opacity(shadowOpacity), radius: 4, x: 0, y: 2)
                }
                .buttonStyle(.plain)
                .animation(.easeInOut(duration: 0.16), value: searchActive)
                .accessibilityLabel("Search")

                Button(action: onRemindersClick) {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "bell")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(colors.text)
                            .frame(width: 44, height: 40)
                        if hasUnreadReminders {
                            Circle()
                                .fill(colors.accent)
                                .overlay {
                                    Circle().strokeBorder(colors.surface, lineWidth: 1.5)
                                }
                                .frame(width: 8, height: 8)
                                .offset(x: -10, y: 9)
                        }
                    }
                    .background(
                        colors.surface,
                        in: UnevenRoundedRectangle(
                            topLeadingRadius: 11,
                            bottomLeadingRadius: 11,
                            bottomTrailingRadius: Radii.pill,
                            topTrailingRadius: Radii.pill,
                            style: .continuous
                        )
                    )
                    .shadow(color: colors.text.opacity(shadowOpacity), radius: 4, x: 0, y: 2)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(hasUnreadReminders ? "Reminders (unread)" : "Reminders")
            }

            Button(action: onSettingsClick) {
                Image(systemName: "gearshape")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(colors.text)
                    .frame(width: 40, height: 40)
                    .background(colors.surface, in: Circle())
                    .shadow(color: colors.text.opacity(shadowOpacity), radius: 4, x: 0, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
    }
}

/// Inline pill search input.
public struct PillSearchBar: View {
    @Environment(\.semanticColors) private var colors

    @Binding private var query: String
    private let placeholder: String
    private let autoFocus: Bool
    private let onSearchAction: (() -> Void)?
    private let onDismiss: (() -> Void)?

    @FocusState private var isFocused: Bool

    public init(
        query: Binding<String>,
        placeholder: String = "Search songs, lyrics, notes",
        autoFocus: Bool = false,
        onSearchAction: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self._query = query
        self.placeholder = placeholder
        self.autoFocus = autoFocus
        self.onSearchAction = onSearchAction
        self.onDismiss = onDismiss
    }

    public var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(colors.text.opacity(0.50))
                .accessibilityHidden(true)

            TextField(placeholder, text: $query)
                .font(SongPadFonts.bodyMedium)
                .foregroundStyle(colors.text)
                .tint(colors.accent)
                .submitLabel(.search)
                .focused($isFocused)
                .onSubmit {
                    onSearchAction?()
                }

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(colors.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            } else if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(colors.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close search")
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 9)
        .background(colors.surface, in: Capsule())
        .shadow(color: colors.text.opacity(colors.isDark ? 0 : 0.06), radius: 4, x: 0, y: 2)
        .onAppear {
            if autoFocus {
                isFocused = true
            }
        }
    }
}

/// Smoothly expanding pill search input.
public struct ExpandableSearchBar: View {
    private let expanded: Bool
    @Binding private var query: String
    private let placeholder: String
    private let onCollapse: () -> Void
    private let onSearchAction: (() -> Void)?

    public init(
        expanded: Bool,
        query: Binding<String>,
        placeholder: String = "Search songs, lyrics, notes",
        onCollapse: @escaping () -> Void,
        onSearchAction: (() -> Void)? = nil
    ) {
        self.expanded = expanded
        self._query = query
        self.placeholder = placeholder
        self.onCollapse = onCollapse
        self.onSearchAction = onSearchAction
    }

    public var body: some View {
        VStack(spacing: 0) {
            if expanded {
                PillSearchBar(
                    query: $query,
                    placeholder: placeholder,
                    autoFocus: true,
                    onSearchAction: onSearchAction,
                    onDismiss: onCollapse
                )
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, 4)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: expanded)
    }
}
