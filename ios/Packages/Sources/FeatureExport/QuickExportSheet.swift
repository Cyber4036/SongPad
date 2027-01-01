import SongPadModel
import SongPadUI
import SwiftUI

/// Bottom sheet allowing the user to pick a song to export from the Library or Settings.
public struct QuickExportSheet: View {
    @Environment(\.semanticColors) private var colors
    @Environment(\.dismiss) private var dismiss

    private let songs: [Song]
    private let onSelectSong: (String) -> Void

    public init(
        songs: [Song],
        onSelectSong: @escaping (String) -> Void
    ) {
        self.songs = songs
        self.onSelectSong = onSelectSong
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Choose a song to export")
                            .font(SongPadFonts.heading(size: 19, relativeTo: .title3))
                            .foregroundStyle(colors.text)
                            .accessibilityAddTraits(.isHeader)
                        Text("Export a .songpad project, audio takes, MIDI, or lyrics.")
                            .font(SongPadFonts.bodySmall)
                            .foregroundStyle(colors.textSecondary)
                    }
                    Spacer()
                    IconAction(systemImage: "xmark", accessibilityLabel: "Close") {
                        dismiss()
                    }
                }

                if songs.isEmpty {
                    EmptyState(
                        systemImage: "music.note",
                        title: "No songs yet",
                        body: "Create a song first before exporting."
                    )
                } else {
                    SheetOptionGroup {
                        ForEach(songs) { song in
                            SheetOptionRow(
                                label: song.name,
                                leadingSystemImage: "square.and.arrow.up",
                                meta: "Export",
                                grouped: true,
                                showTopDivider: song.id != songs.first?.id
                            ) {
                                dismiss()
                                onSelectSong(song.id)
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
