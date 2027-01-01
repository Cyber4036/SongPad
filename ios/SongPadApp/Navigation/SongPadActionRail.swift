import SongPadUI
import SwiftUI

/// Floating vertical glass pill encasing capture and transfer actions in landscape / regular width.
public struct SongPadActionRail: View {
    @Environment(\.semanticColors) private var colors

    private let onLyrics: () -> Void
    private let onPiano: () -> Void
    private let onRecord: () -> Void
    private let onImportFile: () -> Void
    private let onExportBackup: () -> Void
    private let onShareTakes: () -> Void

    public init(
        onLyrics: @escaping () -> Void,
        onPiano: @escaping () -> Void,
        onRecord: @escaping () -> Void,
        onImportFile: @escaping () -> Void = {},
        onExportBackup: @escaping () -> Void = {},
        onShareTakes: @escaping () -> Void = {}
    ) {
        self.onLyrics = onLyrics
        self.onPiano = onPiano
        self.onRecord = onRecord
        self.onImportFile = onImportFile
        self.onExportBackup = onExportBackup
        self.onShareTakes = onShareTakes
    }

    public var body: some View {
        VStack(spacing: 6) {
            RailPillIconButton(
                systemImage: "text.alignleft",
                accessibilityLabel: "Record with Lyrics",
                action: onLyrics
            )

            RailPillIconButton(
                systemImage: "pianokeys",
                accessibilityLabel: "Record with Piano",
                action: onPiano
            )

            Menu {
                Button("Import file", systemImage: "doc.badge.plus", action: onImportFile)
                Button("Export backup", systemImage: "archivebox", action: onExportBackup)
                Button("Share takes", systemImage: "square.and.arrow.up", action: onShareTakes)
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(colors.accent)
                    .frame(minWidth: Dimens.minTouchTarget, minHeight: Dimens.minTouchTarget)
                    .contentShape(Circle())
            }
            .accessibilityLabel("Import or export")

            Rectangle()
                .fill(colors.divider.opacity(0.55))
                .frame(width: 24, height: 0.8)
                .padding(.vertical, 2)

            Button(action: onRecord) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(colors.onAccent)
                    .frame(width: 48, height: 48)
                    .background(colors.record, in: Circle())
                    .shadow(
                        color: colors.text.opacity(colors.isDark ? 0.28 : 0.16),
                        radius: 4,
                        x: 0,
                        y: 2
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Record voice")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
        .background(colors.glassFill, in: Capsule())
        .overlay {
            Capsule().strokeBorder(colors.glassStroke, lineWidth: 1)
        }
        .shadow(
            color: colors.text.opacity(colors.isDark ? 0.22 : 0.10),
            radius: colors.isDark ? 4 : 8,
            x: 0,
            y: 3
        )
        .padding(.leading, 4)
        .padding(.trailing, 10)
        .padding(.vertical, 6)
    }
}

private struct RailPillIconButton: View {
    @Environment(\.semanticColors) private var colors

    let systemImage: String
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(colors.accent)
                .frame(minWidth: Dimens.minTouchTarget, minHeight: Dimens.minTouchTarget)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}
