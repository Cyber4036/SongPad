import SwiftUI

/// Empty / error / unavailable states rendered as real inline components rather than toasts.
public struct EmptyState<Badge: View>: View {
    @Environment(\.semanticColors) private var colors

    private let systemImage: String
    private let title: String
    private let message: String
    private let actionLabel: String?
    private let onAction: (() -> Void)?
    @ViewBuilder private let customBadge: Badge

    public init(
        systemImage: String,
        title: String,
        body: String,
        actionLabel: String? = nil,
        onAction: (() -> Void)? = nil,
        @ViewBuilder customBadge: () -> Badge
    ) {
        self.systemImage = systemImage
        self.title = title
        self.message = body
        self.actionLabel = actionLabel
        self.onAction = onAction
        self.customBadge = customBadge()
    }

    public var body: some View {
        VStack(spacing: Spacing.lg) {
            customBadge

            VStack(spacing: Spacing.sm) {
                Text(title)
                    .font(SongPadFonts.headlineSmall)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(colors.text)

                Text(message)
                    .font(SongPadFonts.bodyMedium)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(colors.textSecondary)
            }

            if let actionLabel, let onAction {
                PrimaryButton(actionLabel, action: onAction)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(Spacing.xxl)
    }
}

public extension EmptyState where Badge == DefaultEmptyBadge {
    init(
        systemImage: String,
        title: String,
        body: String,
        actionLabel: String? = nil,
        onAction: (() -> Void)? = nil
    ) {
        self.init(
            systemImage: systemImage,
            title: title,
            body: body,
            actionLabel: actionLabel,
            onAction: onAction
        ) {
            DefaultEmptyBadge(systemImage: systemImage)
        }
    }
}

public struct DefaultEmptyBadge: View {
    @Environment(\.semanticColors) private var colors
    let systemImage: String

    public var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 26, weight: .medium))
            .foregroundStyle(colors.accent)
            .frame(width: 64, height: 64)
            .background(colors.accentSoft, in: Circle())
            .accessibilityHidden(true)
    }
}

/// Circular theme-adapting monochrome SongPad emblem.
public struct SongPadBrandEmblem: View {
    @Environment(\.semanticColors) private var colors

    private let size: CGFloat

    public init(size: CGFloat = 40) {
        self.size = size
    }

    public var body: some View {
        let strokeWidth: CGFloat = size >= 56 ? 1.25 : 1.0
        Image(systemName: "music.note")
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(colors.text)
            .frame(width: size, height: size)
            .background(colors.surface, in: Circle())
            .overlay {
                Circle().strokeBorder(colors.divider, lineWidth: strokeWidth)
            }
            .shadow(color: colors.text.opacity(colors.isDark ? 0 : 0.08), radius: 4, x: 0, y: 2)
            .accessibilityLabel("SongPad")
    }
}

/// Single dismissible inline disclosure banner (e.g., first-save quality disclosure).
public struct InlineDisclosure: View {
    @Environment(\.semanticColors) private var colors

    private let text: String
    private let actionLabel: String?
    private let onAction: (() -> Void)?
    private let onDismiss: () -> Void

    public init(
        text: String,
        actionLabel: String? = nil,
        onAction: (() -> Void)? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.text = text
        self.actionLabel = actionLabel
        self.onAction = onAction
        self.onDismiss = onDismiss
    }

    public var body: some View {
        HStack(spacing: Spacing.xs) {
            Text(text)
                .font(SongPadFonts.bodySmall)
                .foregroundStyle(colors.text)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let actionLabel, let onAction {
                Button(action: onAction) {
                    Text(actionLabel)
                        .font(SongPadFonts.labelLarge)
                        .foregroundStyle(colors.accent)
                        .padding(.horizontal, Spacing.xs)
                        .padding(.vertical, Spacing.xs)
                }
                .buttonStyle(.plain)
            }

            IconAction(
                systemImage: "xmark",
                accessibilityLabel: "Dismiss",
                tint: colors.textSecondary,
                action: onDismiss
            )
        }
        .padding(.leading, Spacing.lg)
        .padding(.trailing, Spacing.xs)
        .padding(.vertical, Spacing.xs)
        .background(colors.accentSoft, in: RoundedRectangle(cornerRadius: Radii.md, style: .continuous))
    }
}

/// Grouped section heading used by search results, settings, and Song Home.
public struct SectionHeader<Trailing: View>: View {
    @Environment(\.semanticColors) private var colors

    private let text: String
    @ViewBuilder private let trailing: Trailing

    public init(_ text: String, @ViewBuilder trailing: () -> Trailing) {
        self.text = text
        self.trailing = trailing()
    }

    public var body: some View {
        HStack {
            Text(text.uppercased())
                .font(SongPadFonts.labelMedium)
                .foregroundStyle(colors.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            trailing
        }
        .padding(.top, Spacing.lg)
        .padding(.bottom, Spacing.sm)
    }
}

public extension SectionHeader where Trailing == EmptyView {
    init(_ text: String) {
        self.init(text) { EmptyView() }
    }
}
