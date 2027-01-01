import SongPadUI
import SwiftUI

internal struct BatchTakeSelectionBottomBar: View {
    @Environment(\.semanticColors) private var colors

    let selectedCount: Int
    let onCancel: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack {
            SecondaryButton("Cancel", action: onCancel)
            Spacer()
            Button(action: onDelete) {
                Text(selectedCount > 0 ? "Delete (\(selectedCount))" : "Delete")
                    .font(SongPadFonts.heading(size: 14, relativeTo: .callout))
                    .foregroundStyle(selectedCount > 0 ? Color.white : colors.textTertiary)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .frame(minHeight: Dimens.minTouchTarget)
                    .background(
                        selectedCount > 0 ? colors.destructive : colors.surfaceVariant,
                        in: Capsule()
                    )
            }
            .buttonStyle(.plain)
            .disabled(selectedCount == 0)
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.vertical, 12)
        .background(colors.surface)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(colors.divider)
                .frame(height: 1)
        }
    }
}
