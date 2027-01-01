import SongPadUI
import SwiftUI

/// Floating home dock for portrait / compact layouts:
/// `( Lyrics )   ( Piano )   ( ⇅ )   [ (Mic) Record ]`
/// over a soft bottom-to-top `bg` gradient fade so scrolled content glides visibly underneath.
public struct SongPadBottomBar: View {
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
        HStack {
            DockCircleButton(
                systemImage: "text.alignleft",
                accessibilityLabel: "Record with Lyrics",
                action: onLyrics
            )

            Spacer()

            DockCircleButton(
                systemImage: "pianokeys",
                accessibilityLabel: "Record with Piano",
                action: onPiano
            )

            Spacer()

            Menu {
                Button("Import file", systemImage: "doc.badge.plus", action: onImportFile)
                Button("Export backup", systemImage: "archivebox", action: onExportBackup)
                Button("Share takes", systemImage: "square.and.arrow.up", action: onShareTakes)
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(colors.accent)
                    .frame(width: 52, height: 52)
                    .background(colors.surface, in: Circle())
                    .shadow(
                        color: colors.text.opacity(colors.isDark ? 0.25 : 0.12),
                        radius: 7,
                        x: 0,
                        y: 3
                    )
                    .frame(minWidth: Dimens.minTouchTarget, minHeight: Dimens.minTouchTarget)
            }
            .accessibilityLabel("Import or export")

            Spacer()

            Button(action: onRecord) {
                HStack(spacing: 8) {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 18, weight: .semibold))
                    Text("Record")
                        .font(SongPadFonts.body(size: 15, weight: .semibold, relativeTo: .callout))
                        .lineLimit(1)
                }
                .foregroundStyle(colors.onAccent)
                .padding(.horizontal, 20)
                .frame(height: 52)
                .frame(minWidth: Dimens.minTouchTarget, minHeight: Dimens.minTouchTarget)
                .background(colors.record, in: Capsule())
                .shadow(
                    color: colors.text.opacity(colors.isDark ? 0.30 : 0.16),
                    radius: 8,
                    x: 0,
                    y: 4
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Record voice")
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 14)
        .background(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: colors.bg.opacity(0.28), location: 0.55),
                    .init(color: colors.bg.opacity(0.65), location: 0.80),
                    .init(color: colors.bg.opacity(0.92), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        )
    }
}

private struct DockCircleButton: View {
    @Environment(\.semanticColors) private var colors

    let systemImage: String
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(colors.accent)
                .frame(width: 52, height: 52)
                .background(colors.surface, in: Circle())
                .shadow(
                    color: colors.text.opacity(colors.isDark ? 0.25 : 0.12),
                    radius: 7,
                    x: 0,
                    y: 3
                )
                .frame(minWidth: Dimens.minTouchTarget, minHeight: Dimens.minTouchTarget)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}
