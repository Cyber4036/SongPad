import SwiftUI

/// Grouped card container for bottom sheet options, matching `SettingsGroupCard`.
public struct SheetOptionGroup<Content: View>: View {
    @Environment(\.semanticColors) private var colors

    @ViewBuilder private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(colors.text)
        .background(colors.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: colors.text.opacity(colors.isDark ? 0 : 0.05), radius: 4, x: 0, y: 2)
    }
}

/// Option row inside a bottom sheet.
public struct SheetOptionRow<Trailing: View>: View {
    @Environment(\.semanticColors) private var colors

    private let label: String
    private let leadingSystemImage: String?
    private let meta: String?
    private let destructive: Bool
    private let accent: Bool
    private let grouped: Bool
    private let showTopDivider: Bool
    private let action: () -> Void
    @ViewBuilder private let trailing: Trailing

    public init(
        label: String,
        leadingSystemImage: String? = nil,
        meta: String? = nil,
        destructive: Bool = false,
        accent: Bool = false,
        grouped: Bool = false,
        showTopDivider: Bool = false,
        @ViewBuilder trailing: () -> Trailing,
        action: @escaping () -> Void
    ) {
        self.label = label
        self.leadingSystemImage = leadingSystemImage
        self.meta = meta
        self.destructive = destructive
        self.accent = accent
        self.grouped = grouped
        self.showTopDivider = showTopDivider
        self.trailing = trailing()
        self.action = action
    }

    private var foregroundColor: Color {
        if destructive { return colors.destructive }
        if accent { return grouped ? colors.accent : colors.accent800 }
        return colors.text
    }

    private var iconTint: Color {
        if destructive { return colors.destructive }
        if accent { return grouped ? colors.accent : colors.accent800 }
        return colors.textSecondary
    }

    private var backgroundColor: Color {
        if grouped { return .clear }
        if destructive { return colors.surface }
        if accent { return colors.accent100 }
        return colors.surface
    }

    public var body: some View {
        VStack(spacing: 0) {
            if grouped && showTopDivider {
                Rectangle()
                    .fill(colors.divider.opacity(0.55))
                    .frame(height: 0.5)
                    .padding(.leading, leadingSystemImage != nil ? 34 : 0)
            }

            Button(action: action) {
                HStack(spacing: 14) {
                    if let leadingSystemImage {
                        Image(systemName: leadingSystemImage)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(iconTint)
                            .frame(width: 20)
                    }

                    Text(label)
                        .font(SongPadFonts.body(
                            size: 14.5,
                            weight: (destructive || accent) ? .semibold : .medium,
                            relativeTo: .body
                        ))
                        .foregroundStyle(foregroundColor)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let meta, !meta.isEmpty {
                        Text(meta)
                            .font(SongPadFonts.bodySmall)
                            .foregroundStyle(destructive ? colors.destructive.opacity(0.72) : colors.textSecondary)
                    }

                    trailing
                }
                .padding(.horizontal, grouped ? 0 : 16)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(
                backgroundColor,
                in: RoundedRectangle(cornerRadius: grouped ? Radii.md : 22, style: .continuous)
            )
            .shadow(
                color: grouped ? .clear : colors.text.opacity(colors.isDark ? 0 : 0.05),
                radius: 4,
                x: 0,
                y: 2
            )
        }
    }
}

public extension SheetOptionRow where Trailing == EmptyView {
    init(
        label: String,
        leadingSystemImage: String? = nil,
        meta: String? = nil,
        destructive: Bool = false,
        accent: Bool = false,
        grouped: Bool = false,
        showTopDivider: Bool = false,
        action: @escaping () -> Void
    ) {
        self.init(
            label: label,
            leadingSystemImage: leadingSystemImage,
            meta: meta,
            destructive: destructive,
            accent: accent,
            grouped: grouped,
            showTopDivider: showTopDivider,
            trailing: { EmptyView() },
            action: action
        )
    }
}

/// Grouped card container for Settings sections.
public struct SettingsGroupCard<Content: View>: View {
    @Environment(\.semanticColors) private var colors

    private let kicker: String?
    @ViewBuilder private let content: Content

    public init(kicker: String? = nil, @ViewBuilder content: () -> Content) {
        self.kicker = kicker
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let kicker, !kicker.isEmpty {
                Text(kicker)
                    .font(SongPadFonts.labelMedium)
                    .foregroundStyle(colors.textSecondary)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
            }
            content
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(colors.text)
        .background(colors.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: colors.text.opacity(colors.isDark ? 0 : 0.05), radius: 4, x: 0, y: 2)
        .padding(.horizontal, 20)
    }
}

/// A row inside a Settings card or detail sheet.
public struct SettingRow<Trailing: View>: View {
    @Environment(\.semanticColors) private var colors

    private let title: String
    private let subtitle: String?
    private let showTopDivider: Bool
    private let leadingSystemImage: String?
    private let trailingValue: String?
    private let showChevron: Bool
    private let action: (() -> Void)?
    @ViewBuilder private let trailing: Trailing

    public init(
        title: String,
        subtitle: String? = nil,
        showTopDivider: Bool = false,
        leadingSystemImage: String? = nil,
        trailingValue: String? = nil,
        showChevron: Bool = false,
        @ViewBuilder trailing: () -> Trailing,
        action: (() -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.showTopDivider = showTopDivider
        self.leadingSystemImage = leadingSystemImage
        self.trailingValue = trailingValue
        self.showChevron = showChevron
        self.action = action
        self.trailing = trailing()
    }

    public var body: some View {
        VStack(spacing: 0) {
            if showTopDivider {
                Rectangle()
                    .fill(colors.divider.opacity(0.55))
                    .frame(height: 0.5)
                    .padding(.leading, leadingSystemImage != nil ? 34 : 0)
            }

            if let action {
                Button(action: action) {
                    rowContent
                }
                .buttonStyle(.plain)
            } else {
                rowContent
            }
        }
    }

    private var rowContent: some View {
        HStack(spacing: 14) {
            if let leadingSystemImage {
                Image(systemName: leadingSystemImage)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(colors.textSecondary)
                    .frame(width: 20)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(SongPadFonts.body(size: 14.5, weight: .medium, relativeTo: .body))
                    .foregroundStyle(colors.text)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(SongPadFonts.bodySmall)
                        .foregroundStyle(colors.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let trailingValue {
                Text(trailingValue)
                    .font(SongPadFonts.body(size: 13.5, relativeTo: .footnote))
                    .foregroundStyle(colors.textSecondary)
                    .lineLimit(1)
            }

            trailing

            if showChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(colors.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 50)
        .contentShape(Rectangle())
    }
}

public extension SettingRow where Trailing == EmptyView {
    init(
        title: String,
        subtitle: String? = nil,
        showTopDivider: Bool = false,
        leadingSystemImage: String? = nil,
        trailingValue: String? = nil,
        showChevron: Bool = false,
        action: (() -> Void)? = nil
    ) {
        self.init(
            title: title,
            subtitle: subtitle,
            showTopDivider: showTopDivider,
            leadingSystemImage: leadingSystemImage,
            trailingValue: trailingValue,
            showChevron: showChevron,
            trailing: { EmptyView() },
            action: action
        )
    }
}
