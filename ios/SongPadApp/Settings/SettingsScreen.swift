import SongPadModel
import SongPadUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

public struct SettingsScreen: View {
    @Environment(\.semanticColors) private var colors
    @Environment(\.scenePhase) private var scenePhase

    @Bindable private var store: SettingsStore
    private let onBack: () -> Void
    private let onOpenReminders: () -> Void
    private let onOpenUnifiedImport: () -> Void

    @State private var showLicensesSheet = false

    public init(
        store: SettingsStore,
        onBack: @escaping () -> Void,
        onOpenReminders: @escaping () -> Void,
        onOpenUnifiedImport: @escaping () -> Void
    ) {
        self.store = store
        self.onBack = onBack
        self.onOpenReminders = onOpenReminders
        self.onOpenUnifiedImport = onOpenUnifiedImport
    }

    public var body: some View {
        VStack(spacing: 0) {
            SongPadTopBar(
                title: "Settings",
                onBack: onBack,
                centeredTitle: true
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    SettingsAppearanceSection(
                        preference: store.themePreference,
                        onSelectPreference: { pref in
                            Task { await store.setThemePreference(pref) }
                        }
                    )

                    SettingsPermissionsSection(
                        micGranted: store.micGranted,
                        notificationsGranted: store.notificationsGranted,
                        nudgesEnabled: $store.isNudgesEnabled,
                        onOpenAppSettings: openAppSettings,
                        onOpenReminders: onOpenReminders
                    )

                    SettingsAudioStorageSection(
                        isLossless: $store.isLosslessRecording,
                        storageUsedBytes: store.storageUsedBytes,
                        takeDirCount: store.takeDirCount,
                        onRefreshStorage: {
                            Task { await store.refreshStorage() }
                        }
                    )

                    SettingsBackupExportSection(
                        onOpenUnifiedImport: onOpenUnifiedImport
                    )

                    SettingsAboutSection(
                        onOpenLicenses: { showLicensesSheet = true }
                    )

                    Spacer(minLength: Spacing.xxxl)
                }
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .background(colors.bg.ignoresSafeArea())
        .navigationTitle("Settings")
        .navigationBarBackButtonHidden(true)
        .modifier(HiddenSettingsNavTitleModifier())
        .task {
            await store.refreshStorage()
            await store.refreshPermissions()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await store.refreshStorage()
                    await store.refreshPermissions()
                }
            }
        }
        .sheet(isPresented: $showLicensesSheet) {
            OpenSourceLicensesSheet()
        }
    }

    private func openAppSettings() {
        #if canImport(UIKit) && !os(watchOS)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
        #endif
    }
}

private struct HiddenSettingsNavTitleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .toolbarTitleDisplayMode(.inline)
                .toolbar(removing: .title)
        } else {
            content.navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Sections

private struct SettingsAppearanceSection: View {
    @Environment(\.semanticColors) private var colors

    let preference: ThemePreference
    let onSelectPreference: (ThemePreference) -> Void

    private var isMelodyFamily: Bool {
        preference.personality == .melodyStudio
    }

    var body: some View {
        SettingsSectionLabel("Appearance")

        SettingsGroupCard {
            SettingRow(
                title: "Style",
                leadingSystemImage: "paintpalette",
                trailingValue: isMelodyFamily ? "Melody Studio" : "SongPad",
                trailing: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(isMelodyFamily ? Color(red: 0.48, green: 0.18, blue: 0.97) : Color(red: 0.78, green: 0.44, blue: 0.22))
                            .frame(width: 10, height: 10)
                        Circle()
                            .fill(isMelodyFamily ? Color(red: 0.0, green: 0.70, blue: 0.78) : Color(red: 0.48, green: 0.54, blue: 0.37))
                            .frame(width: 10, height: 10)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(colors.textTertiary)
                    }
                }
            ) {
                let nextPersonality: ThemeVariant.Personality = isMelodyFamily ? .songPad : .melodyStudio
                onSelectPreference(ThemePreference(personality: nextPersonality, mode: preference.mode))
            }

            HStack(spacing: 14) {
                Image(systemName: "circle.lefthalf.filled")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(colors.textSecondary)
                    .frame(width: 20)

                Text("Theme")
                    .font(SongPadFonts.body(size: 14.5, weight: .medium, relativeTo: .body))
                    .foregroundStyle(colors.text)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Menu {
                    ForEach([ThemeMode.system, .dark, .light], id: \.self) { mode in
                        Button {
                            onSelectPreference(ThemePreference(personality: preference.personality, mode: mode))
                        } label: {
                            if preference.mode == mode {
                                Label(mode.displayName, systemImage: "checkmark")
                            } else {
                                Text(mode.displayName)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(preference.mode.displayName)
                            .font(SongPadFonts.body(size: 13.5, relativeTo: .footnote))
                            .foregroundStyle(colors.textSecondary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(colors.textTertiary)
                    }
                }
            }
            .padding(.vertical, 10)
            .frame(minHeight: 50)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(colors.divider.opacity(0.55))
                    .frame(height: 0.5)
                    .padding(.leading, 34)
            }
        }

        SettingsHelperCaption(
            isMelodyFamily
                ? "Violet and cyan synth palette across light and dark modes."
                : "Warm studio paper and terracotta across light and dark modes."
        )
    }
}

private struct SettingsPermissionsSection: View {
    @Environment(\.semanticColors) private var colors

    let micGranted: Bool
    let notificationsGranted: Bool
    @Binding var nudgesEnabled: Bool
    let onOpenAppSettings: () -> Void
    let onOpenReminders: () -> Void

    var body: some View {
        SettingsSectionLabel("Permissions & alerts")

        SettingsGroupCard {
            SettingRow(
                title: "Microphone",
                leadingSystemImage: "mic",
                trailingValue: micGranted ? "Allowed" : "Off",
                showChevron: true,
                action: onOpenAppSettings
            )

            SettingRow(
                title: "Notifications",
                showTopDivider: true,
                leadingSystemImage: "bell",
                trailingValue: notificationsGranted ? "Allowed" : "Off",
                showChevron: true,
                action: onOpenAppSettings
            )

            SettingRow(
                title: "Reminders",
                showTopDivider: true,
                leadingSystemImage: "bell.badge",
                trailing: {
                    Toggle("Reminders", isOn: $nudgesEnabled)
                        .labelsHidden()
                        .tint(colors.accent)
                },
                action: onOpenReminders
            )
        }

        SettingsHelperCaption("Notifications fire for reminders you create or set on a song or take.")
    }
}

private struct SettingsAudioStorageSection: View {
    @Environment(\.semanticColors) private var colors

    @Binding var isLossless: Bool
    let storageUsedBytes: Int64
    let takeDirCount: Int
    let onRefreshStorage: () -> Void

    var body: some View {
        SettingsSectionLabel("Audio & storage")

        SettingsGroupCard {
            SettingRow(
                title: "Lossless recording",
                subtitle: "Applies to new recordings only",
                leadingSystemImage: "waveform",
                trailingValue: isLossless ? "FLAC" : "Standard",
                trailing: {
                    Toggle("Lossless recording", isOn: $isLossless)
                        .labelsHidden()
                        .tint(colors.accent)
                },
                action: { isLossless.toggle() }
            )

            SettingRow(
                title: "On this device",
                showTopDivider: true,
                leadingSystemImage: "internaldrive",
                trailingValue: Self.formatBytes(storageUsedBytes),
                action: onRefreshStorage
            )
        }

        SettingsHelperCaption(
            "\(takeDirCount) take\(takeDirCount == 1 ? "" : "s") stored offline on this device. Export anytime to keep a copy elsewhere."
        )
    }

    private static func formatBytes(_ bytes: Int64) -> String {
        if bytes < 1024 * 1024 {
            return "\(bytes / 1024) KB"
        }
        return String(format: "%.1f MB", Double(bytes) / (1024.0 * 1024.0))
    }
}

private struct SettingsBackupExportSection: View {
    let onOpenUnifiedImport: () -> Void

    var body: some View {
        SettingsSectionLabel("Backup & export")

        SettingsGroupCard {
            SettingRow(
                title: "Import projects, audio, MIDI or lyrics",
                leadingSystemImage: "doc.badge.plus",
                showChevron: true,
                action: onOpenUnifiedImport
            )

            SettingRow(
                title: "Export formats",
                showTopDivider: true,
                leadingSystemImage: "folder",
                trailingValue: ".songpad · .zip · .mid · audio"
            )
        }

        SettingsHelperCaption("Per-song and per-take export stays inside each song's options sheet.")
    }
}

private struct SettingsAboutSection: View {
    @Environment(\.semanticColors) private var colors

    let onOpenLicenses: () -> Void

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    var body: some View {
        SettingsSectionLabel("About")

        SettingsGroupCard {
            HStack(spacing: 14) {
                SongPadBrandEmblem(size: 46)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text("SongPad")
                            .font(SongPadFonts.heading(size: 18, relativeTo: .headline))
                            .foregroundStyle(colors.text)
                        TagChip("v\(appVersion)", tone: .neutral)
                    }
                    Text("Catch the idea before it's gone.")
                        .font(SongPadFonts.bodySmall)
                        .foregroundStyle(colors.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 12)

            SettingRow(
                title: "Open source licenses",
                showTopDivider: true,
                leadingSystemImage: "doc.text",
                showChevron: true,
                action: onOpenLicenses
            )

            SettingRow(
                title: "Privacy",
                showTopDivider: true,
                leadingSystemImage: "lock",
                trailingValue: "Offline only"
            )
        }

        SettingsHelperCaption("Audio never leaves your device. No accounts, no analytics, no network.")
    }
}

private struct SettingsSectionLabel: View {
    @Environment(\.semanticColors) private var colors
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(SongPadFonts.body(size: 12.5, weight: .medium, relativeTo: .caption))
            .foregroundStyle(colors.textSecondary)
            .padding(.leading, 36)
            .padding(.trailing, 20)
            .padding(.top, 22)
            .padding(.bottom, 8)
    }
}

private struct SettingsHelperCaption: View {
    @Environment(\.semanticColors) private var colors
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(SongPadFonts.bodySmall)
            .foregroundStyle(colors.textTertiary)
            .padding(.leading, 36)
            .padding(.trailing, 28)
            .padding(.top, 6)
    }
}

private struct OpenSourceLicensesSheet: View {
    @Environment(\.semanticColors) private var colors
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {
                HStack {
                    Text("Open source licenses")
                        .font(SongPadFonts.heading(size: 19, relativeTo: .title3))
                        .foregroundStyle(colors.text)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    IconAction(systemImage: "xmark", accessibilityLabel: "Close") {
                        dismiss()
                    }
                }

                SheetOptionGroup {
                    VStack(alignment: .leading, spacing: Spacing.md) {
                        LicenseEntry(
                            title: "Caprasimo",
                            detail: "SIL Open Font License 1.1 — Jeremy Tribby"
                        )
                        LicenseEntry(
                            title: "Figtree",
                            detail: "SIL Open Font License 1.1 — Erik Kennedy"
                        )
                        LicenseEntry(
                            title: "Salamander Grand Piano Samples",
                            detail: "Creative Commons CC0 1.0 Public Domain"
                        )
                        LicenseEntry(
                            title: "LAME MP3 Encoder",
                            detail: "GNU Lesser General Public License (LGPL) 2.1"
                        )
                        LicenseEntry(
                            title: "GRDB.swift",
                            detail: "MIT License — Gwendal Roué"
                        )
                        LicenseEntry(
                            title: "ZIPFoundation",
                            detail: "MIT License — Thomas Zoechling"
                        )
                    }
                    .padding(.vertical, 12)
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, 18)
            .padding(.bottom, 28)
        }
        .background(colors.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Radii.sheet)
    }
}

private struct LicenseEntry: View {
    @Environment(\.semanticColors) private var colors

    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(SongPadFonts.body(size: 14, weight: .semibold, relativeTo: .subheadline))
                .foregroundStyle(colors.text)
            Text(detail)
                .font(SongPadFonts.bodySmall)
                .foregroundStyle(colors.textSecondary)
        }
    }
}
