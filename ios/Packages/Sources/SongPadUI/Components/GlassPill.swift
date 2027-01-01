import SwiftUI

/// Restrained translucent glass pill with a hairline stroke, used by the recording control group
/// and the floating ribbon player. Intentionally avoids iOS Liquid Glass APIs.
public struct GlassPill<Content: View>: View {
    @Environment(\.semanticColors) private var colors

    private let minHeight: CGFloat
    private let horizontalPadding: CGFloat
    private let verticalPadding: CGFloat
    private let spacing: CGFloat
    @ViewBuilder private let content: Content

    public init(
        minHeight: CGFloat = Dimens.glassPillHeight,
        horizontalPadding: CGFloat = Spacing.md,
        verticalPadding: CGFloat = Spacing.sm,
        spacing: CGFloat = Spacing.sm,
        @ViewBuilder content: () -> Content
    ) {
        self.minHeight = minHeight
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        HStack(spacing: spacing) {
            content
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)
        .frame(minHeight: minHeight)
        .foregroundStyle(colors.text)
        .background(colors.glassFill, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(colors.glassStroke, lineWidth: 1)
        }
        .shadow(
            color: colors.text.opacity(colors.isDark ? 0.30 : 0.10),
            radius: 10,
            x: 0,
            y: 4
        )
    }
}
