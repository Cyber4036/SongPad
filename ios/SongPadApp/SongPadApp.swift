import FeatureCapture
import FeatureExport
import FeatureNudges
import FeatureSearch
import FeatureSong
import Foundation
import SongPadModel
import SongPadUI
import SwiftUI
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#endif
#if canImport(UserNotifications)
@preconcurrency import UserNotifications
#endif

@MainActor
@Observable
public final class AppRouter {
    public var path: [AppRoute] = []
    public var activeSheet: AppSheet?
    public var isFileImporterPresented = false
    public var pendingImportSongId: String?
    public var libraryBottomBarVisible = true
    public var isKeyboardVisible = false

    public init() {}

    public func push(_ route: AppRoute) {
        path.append(route)
    }

    public func pop() {
        if !path.isEmpty {
            path.removeLast()
        }
    }

    public func popToRoot() {
        path.removeAll()
    }

    public func applyDeepLink(_ resolution: DeepLinkResolution) {
        switch resolution {
        case .library:
            popToRoot()
        case .stagedImport:
            activeSheet = .unifiedImport
        case .route(let target):
            let isRecordingOnStack = path.contains {
                if case .record = $0 { return true }
                return false
            }
            if isRecordingOnStack {
                path.append(target)
            } else {
                path = [target]
            }
        }
    }
}

#if canImport(UserNotifications)
private final class AppNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    private let onReceiveDeepLink: @MainActor @Sendable (URL) async -> Void

    init(onReceiveDeepLink: @escaping @MainActor @Sendable (URL) async -> Void) {
        self.onReceiveDeepLink = onReceiveDeepLink
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        let takeId = info[LocalNotificationReminderScheduler.userInfoTakeIdKey] as? String
        let songId = info[LocalNotificationReminderScheduler.userInfoSongIdKey] as? String

        let url: URL?
        if let takeId, !takeId.isEmpty {
            url = URL(string: "songpad://take/\(takeId)")
        } else if let songId, !songId.isEmpty {
            url = URL(string: "songpad://song/\(songId)")
        } else {
            url = URL(string: "songpad://library")
        }

        if let url {
            await onReceiveDeepLink(url)
        }
    }
}
#endif

@main
public struct SongPadApp: App {
    @Environment(\.scenePhase) private var scenePhase

    @State private var container: AppContainer
    @State private var router = AppRouter()
    @State private var notificationDelegateHolder: NotificationDelegateBox?

    public init() {
        SongPadFonts.registerIfNeeded()
        _container = State(initialValue: AppContainer())
    }

    private static var importableContentTypes: [UTType] {
        [
            UTType(exportedAs: "com.songpad.project", conformingTo: .zip),
            .zip,
            .audio,
            .midi,
            .plainText,
            .data,
        ]
    }

    public var body: some Scene {
        WindowGroup {
            SongPadThemeContainer(preference: container.settingsStore.themePreference) {
                RootNavigationView(
                    container: container,
                    router: router
                )
                .task {
                    await performStartupTasks()
                }
                .onOpenURL { url in
                    Task {
                        await handleIncomingURL(url)
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    handleScenePhaseChange(phase)
                }
                .onChange(of: container.importStore.state.isOpen) { _, isOpen in
                    if isOpen && router.activeSheet != .unifiedImport {
                        router.activeSheet = .unifiedImport
                    }
                }
                .sheet(item: $router.activeSheet) { sheet in
                    AppSheetContent(
                        sheet: sheet,
                        container: container,
                        router: router
                    )
                }
                .fileImporter(
                    isPresented: $router.isFileImporterPresented,
                    allowedContentTypes: Self.importableContentTypes,
                    allowsMultipleSelection: true
                ) { result in
                    let preselectedSongId = router.pendingImportSongId
                    router.pendingImportSongId = nil
                    if case .success(let urls) = result, !urls.isEmpty {
                        Task {
                            await stagePickedURLs(urls, preselectedSongId: preselectedSongId)
                        }
                    }
                }
            }
        }
    }

    private func performStartupTasks() async {
        installNotificationDelegateIfNeeded()
        container.maintenanceScheduler.registerAndSchedule()
        container.maintenanceScheduler.runOpportunisticCheckIfNeeded()

        Task.detached(priority: .utility) { [recovery = container.recoveryManager] in
            await recovery.scanOnce()
        }

        if await container.importCoordinator.drainStagedImports(into: container.importStore) {
            router.activeSheet = .unifiedImport
        }
    }

    private func installNotificationDelegateIfNeeded() {
        #if canImport(UserNotifications)
        guard Bundle.main.bundleIdentifier != nil, notificationDelegateHolder == nil else { return }
        let delegate = AppNotificationDelegate { [weak container, weak router] url in
            guard let container, let router else { return }
            if let resolution = await container.deepLinkResolver.resolve(url: url) {
                router.applyDeepLink(resolution)
            }
        }
        UNUserNotificationCenter.current().delegate = delegate
        notificationDelegateHolder = NotificationDelegateBox(delegate: delegate)
        #endif
    }

    private func handleScenePhaseChange(_ phase: ScenePhase) {
        switch phase {
        case .active:
            container.maintenanceScheduler.runOpportunisticCheckIfNeeded()
            container.nudgesStore.refreshNow()
            Task {
                await container.settingsStore.refreshPermissions()
                container.nudgesStore.setNotificationPermission(container.settingsStore.notificationsGranted)
                if await container.importCoordinator.drainStagedImports(into: container.importStore) {
                    router.activeSheet = .unifiedImport
                }
            }
        case .inactive, .background:
            Task {
                _ = await container.lyricsRepository.flushDrafts()
            }
        @unknown default:
            break
        }
    }

    private func handleIncomingURL(_ url: URL) async {
        if url.scheme?.lowercased() == "songpad" {
            guard let resolution = await container.deepLinkResolver.resolve(url: url) else {
                return
            }
            if resolution == .stagedImport {
                _ = await container.importCoordinator.drainStagedImports(into: container.importStore)
                router.activeSheet = .unifiedImport
            } else {
                router.applyDeepLink(resolution)
            }
            return
        }

        if url.isFileURL {
            if await container.importCoordinator.handleIncomingFileURL(url, into: container.importStore) {
                router.activeSheet = .unifiedImport
            }
        }
    }

    private func stagePickedURLs(_ urls: [URL], preselectedSongId: String?) async {
        var accessedURLs: [URL] = []
        for url in urls {
            if url.startAccessingSecurityScopedResource() {
                accessedURLs.append(url)
            }
        }
        defer {
            for url in accessedURLs {
                url.stopAccessingSecurityScopedResource()
            }
        }
        await container.importStore.stageURLs(urls, preselectedSongId: preselectedSongId)
        if container.importStore.state.isOpen {
            router.activeSheet = .unifiedImport
        }
    }
}

private final class NotificationDelegateBox {
    let delegate: AnyObject
    init(delegate: AnyObject) {
        self.delegate = delegate
    }
}

// MARK: - Root Navigation & Destination Isolation

private struct RootNavigationView: View {
    @Environment(\.semanticColors) private var colors
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let container: AppContainer
    @Bindable var router: AppRouter

    private var useSideRail: Bool {
        verticalSizeClass == .compact || horizontalSizeClass == .regular
    }

    private var showFloatingDock: Bool {
        router.path.isEmpty && router.libraryBottomBarVisible && !router.isKeyboardVisible
    }

    var body: some View {
        NavigationStack(path: $router.path) {
            RootLibraryContainer(
                container: container,
                router: router,
                useSideRail: useSideRail,
                showFloatingDock: showFloatingDock
            )
            .navigationDestination(for: AppRoute.self) { route in
                switch route {
                case .record(let songId, let initialType, let autoStart, let openLyrics):
                    RecordDestinationView(
                        container: container,
                        songId: songId,
                        initialType: initialType,
                        autoStart: autoStart,
                        openLyrics: openLyrics,
                        onNavigateToSong: { targetSongId in
                            router.pop()
                            if songId == nil {
                                router.push(.songDetail(songId: targetSongId, tab: .home, targetId: nil))
                            }
                        },
                        onClose: { router.pop() }
                    )

                case .songDetail(let songId, let tab, let targetId):
                    SongDetailDestinationView(
                        container: container,
                        songId: songId,
                        initialTab: tab,
                        targetId: targetId,
                        onBack: { router.pop() },
                        onRecord: { id in
                            router.push(.record(songId: id, initialType: .voice, autoStart: true, openLyrics: false))
                        },
                        onExport: { id in
                            router.push(.export(songId: id, takeId: nil))
                        },
                        onSearchInSong: { id in
                            router.push(.search(songId: id))
                        },
                        onExportTake: { id, takeId in
                            router.push(.export(songId: id, takeId: takeId))
                        },
                        onRequestImport: { targetSongId in
                            router.pendingImportSongId = targetSongId
                            router.isFileImporterPresented = true
                        },
                        onLaunchPiano: { id in
                            router.push(.record(songId: id, initialType: .piano, autoStart: false, openLyrics: false))
                        },
                        onLaunchLyrics: { id in
                            router.push(.record(songId: id, initialType: .voice, autoStart: false, openLyrics: true))
                        }
                    )

                case .search(let songId):
                    SearchDestinationView(
                        container: container,
                        songId: songId,
                        onBack: { router.pop() },
                        onOpenSong: { id in
                            router.push(.songDetail(songId: id, tab: .home, targetId: nil))
                        },
                        onOpenLyrics: { sId, sectionId in
                            router.push(.songDetail(songId: sId, tab: .lyrics, targetId: sectionId))
                        },
                        onOpenStandaloneLyrics: { docId in
                            router.popToRoot()
                            container.libraryStore.openStandaloneLyrics(documentId: docId)
                        },
                        onOpenNotes: { sId, noteId in
                            router.push(.songDetail(songId: sId, tab: .notes, targetId: noteId))
                        },
                        onOpenTakes: { sId, takeId in
                            router.push(.songDetail(songId: sId, tab: .takes, targetId: takeId))
                        }
                    )

                case .export(let songId, let takeId):
                    ExportDestinationView(
                        container: container,
                        songId: songId,
                        takeId: takeId,
                        onBack: { router.pop() }
                    )

                case .settings:
                    SettingsScreen(
                        store: container.settingsStore,
                        onBack: { router.pop() },
                        onOpenReminders: { router.activeSheet = .reminders },
                        onOpenUnifiedImport: {
                            router.pendingImportSongId = nil
                            router.isFileImporterPresented = true
                        }
                    )
                }
            }
        }
        .background(colors.bg.ignoresSafeArea())
        .modifier(KeyboardVisibilityObserver(isKeyboardVisible: $router.isKeyboardVisible))
    }
}

private struct RootLibraryContainer: View {
    let container: AppContainer
    let router: AppRouter
    let useSideRail: Bool
    let showFloatingDock: Bool

    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                LibraryScreen(
                    store: container.libraryStore,
                    hasUnreadReminders: container.nudgesStore.summary.hasUnread,
                    onOpenSong: { songId in
                        router.push(.songDetail(songId: songId, tab: .home, targetId: nil))
                    },
                    onOpenSettings: {
                        router.push(.settings)
                    },
                    onOpenReminders: {
                        router.activeSheet = .reminders
                    },
                    onRecord: {
                        router.push(.record(songId: nil, initialType: .voice, autoStart: true, openLyrics: false))
                    },
                    onExportSong: { songId in
                        router.push(.export(songId: songId, takeId: nil))
                    },
                    onSetSongReminder: { song in
                        router.activeSheet = .setSongReminder(song)
                    },
                    onOpenLyrics: { songId, sectionId in
                        router.push(.songDetail(songId: songId, tab: .lyrics, targetId: sectionId))
                    },
                    onOpenNotes: { songId, noteId in
                        router.push(.songDetail(songId: songId, tab: .notes, targetId: noteId))
                    },
                    onOpenTakes: { songId, takeId in
                        router.push(.songDetail(songId: songId, tab: .takes, targetId: takeId))
                    },
                    onBottomBarVisibilityChange: { visible in
                        router.libraryBottomBarVisible = visible
                    }
                )

                if showFloatingDock && !useSideRail {
                    SongPadBottomBar(
                        onLyrics: {
                            router.push(.record(songId: nil, initialType: .voice, autoStart: false, openLyrics: true))
                        },
                        onPiano: {
                            router.push(.record(songId: nil, initialType: .piano, autoStart: false, openLyrics: false))
                        },
                        onRecord: {
                            router.push(.record(songId: nil, initialType: .voice, autoStart: true, openLyrics: false))
                        },
                        onImportFile: {
                            router.pendingImportSongId = nil
                            router.isFileImporterPresented = true
                        },
                        onExportBackup: { openQuickExport() },
                        onShareTakes: { openQuickExport() }
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if showFloatingDock && useSideRail {
                SongPadActionRail(
                    onLyrics: {
                        router.push(.record(songId: nil, initialType: .voice, autoStart: false, openLyrics: true))
                    },
                    onPiano: {
                        router.push(.record(songId: nil, initialType: .piano, autoStart: false, openLyrics: false))
                    },
                    onRecord: {
                        router.push(.record(songId: nil, initialType: .voice, autoStart: true, openLyrics: false))
                    },
                    onImportFile: {
                        router.pendingImportSongId = nil
                        router.isFileImporterPresented = true
                    },
                    onExportBackup: { openQuickExport() },
                    onShareTakes: { openQuickExport() }
                )
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.22), value: showFloatingDock)
    }

    private func openQuickExport() {
        let songs = container.libraryStore.state.songs
        switch songs.count {
        case 0:
            router.push(.settings)
        case 1:
            router.push(.export(songId: songs[0].id, takeId: nil))
        default:
            router.activeSheet = .quickExport
        }
    }
}

private struct RecordDestinationView: View {
    @State private var store: CaptureStore
    private let songId: String?
    private let initialType: TakeType
    private let autoStart: Bool
    private let openLyrics: Bool
    private let onNavigateToSong: (String) -> Void
    private let onClose: () -> Void

    init(
        container: AppContainer,
        songId: String?,
        initialType: TakeType,
        autoStart: Bool,
        openLyrics: Bool,
        onNavigateToSong: @escaping (String) -> Void,
        onClose: @escaping () -> Void
    ) {
        _store = State(initialValue: container.makeCaptureStore())
        self.songId = songId
        self.initialType = initialType
        self.autoStart = autoStart
        self.openLyrics = openLyrics
        self.onNavigateToSong = onNavigateToSong
        self.onClose = onClose
    }

    var body: some View {
        RecordScreen(
            store: store,
            songId: songId,
            initialType: initialType,
            autoStart: autoStart,
            openLyrics: openLyrics,
            onNavigateToSong: onNavigateToSong,
            onClose: onClose
        )
    }
}

private struct SongDetailDestinationView: View {
    @State private var store: SongDetailStore
    private let songId: String
    private let initialTab: SongDetailTab
    private let targetId: String?
    private let onBack: () -> Void
    private let onRecord: (String) -> Void
    private let onExport: (String) -> Void
    private let onSearchInSong: (String) -> Void
    private let onExportTake: (String, String) -> Void
    private let onRequestImport: (String) -> Void
    private let onLaunchPiano: (String) -> Void
    private let onLaunchLyrics: (String) -> Void

    init(
        container: AppContainer,
        songId: String,
        initialTab: SongDetailTab,
        targetId: String?,
        onBack: @escaping () -> Void,
        onRecord: @escaping (String) -> Void,
        onExport: @escaping (String) -> Void,
        onSearchInSong: @escaping (String) -> Void,
        onExportTake: @escaping (String, String) -> Void,
        onRequestImport: @escaping (String) -> Void,
        onLaunchPiano: @escaping (String) -> Void,
        onLaunchLyrics: @escaping (String) -> Void
    ) {
        _store = State(initialValue: container.makeSongDetailStore())
        self.songId = songId
        self.initialTab = initialTab
        self.targetId = targetId
        self.onBack = onBack
        self.onRecord = onRecord
        self.onExport = onExport
        self.onSearchInSong = onSearchInSong
        self.onExportTake = onExportTake
        self.onRequestImport = onRequestImport
        self.onLaunchPiano = onLaunchPiano
        self.onLaunchLyrics = onLaunchLyrics
    }

    var body: some View {
        SongDetailScreen(
            store: store,
            songId: songId,
            initialTab: initialTab,
            targetId: targetId,
            onBack: onBack,
            onRecord: onRecord,
            onExport: onExport,
            onSearchInSong: onSearchInSong,
            onExportTake: onExportTake,
            onRequestImport: onRequestImport,
            onLaunchPiano: onLaunchPiano,
            onLaunchLyrics: onLaunchLyrics
        )
    }
}

private struct SearchDestinationView: View {
    @State private var store: SearchStore
    private let songId: String?
    private let onBack: () -> Void
    private let onOpenSong: (String) -> Void
    private let onOpenLyrics: (String, String) -> Void
    private let onOpenStandaloneLyrics: (String) -> Void
    private let onOpenNotes: (String, String) -> Void
    private let onOpenTakes: (String, String) -> Void

    init(
        container: AppContainer,
        songId: String?,
        onBack: @escaping () -> Void,
        onOpenSong: @escaping (String) -> Void,
        onOpenLyrics: @escaping (String, String) -> Void,
        onOpenStandaloneLyrics: @escaping (String) -> Void,
        onOpenNotes: @escaping (String, String) -> Void,
        onOpenTakes: @escaping (String, String) -> Void
    ) {
        _store = State(initialValue: container.makeSearchStore())
        self.songId = songId
        self.onBack = onBack
        self.onOpenSong = onOpenSong
        self.onOpenLyrics = onOpenLyrics
        self.onOpenStandaloneLyrics = onOpenStandaloneLyrics
        self.onOpenNotes = onOpenNotes
        self.onOpenTakes = onOpenTakes
    }

    var body: some View {
        SearchScreen(
            store: store,
            songId: songId,
            onBack: onBack,
            onOpenSong: onOpenSong,
            onOpenLyrics: onOpenLyrics,
            onOpenStandaloneLyrics: onOpenStandaloneLyrics,
            onOpenNotes: onOpenNotes,
            onOpenTakes: onOpenTakes
        )
    }
}

private struct ExportDestinationView: View {
    @State private var store: ExportStore
    private let songId: String
    private let takeId: String?
    private let onBack: () -> Void

    init(
        container: AppContainer,
        songId: String,
        takeId: String?,
        onBack: @escaping () -> Void
    ) {
        _store = State(initialValue: container.makeExportStore())
        self.songId = songId
        self.takeId = takeId
        self.onBack = onBack
    }

    var body: some View {
        ExportScreen(
            store: store,
            songId: songId,
            takeId: takeId,
            onBack: onBack
        )
    }
}

// MARK: - Root Modal Sheets

private struct AppSheetContent: View {
    let sheet: AppSheet
    let container: AppContainer
    let router: AppRouter

    var body: some View {
        switch sheet {
        case .reminders:
            let summary = container.nudgesStore.summary
            RemindersSheet(
                dueReminders: summary.dueReminders.map { $0.toSheetItem() },
                scheduledReminders: summary.scheduledReminders.map { $0.toSheetItem() },
                onDismiss: { router.activeSheet = nil },
                onOpenReminder: { songId, takeId in
                    router.activeSheet = nil
                    let matchedReminder = Self.matchingReminder(
                        in: summary.reminders,
                        songId: songId,
                        takeId: takeId
                    )
                    Task {
                        if let matchedReminder {
                            await container.nudgesStore.clearReminder(matchedReminder.id)
                        }
                        if let takeId {
                            let resolution = await container.deepLinkResolver.resolve(host: "take", id: takeId)
                            router.applyDeepLink(resolution)
                        } else if !songId.isEmpty {
                            let resolution = await container.deepLinkResolver.resolve(host: "song", id: songId)
                            router.applyDeepLink(resolution)
                        }
                    }
                },
                onClearReminder: { id in
                    Task { await container.nudgesStore.clearReminder(id) }
                },
                onMarkAllRead: summary.hasUnread ? {
                    Task { await container.nudgesStore.markAllRead() }
                } : nil,
                onCreateCustomReminder: { title, presetRaw in
                    if let preset = ReminderPreset(rawValue: presetRaw) {
                        Task {
                            _ = await container.nudgesStore.createCustomReminder(title: title, preset: preset)
                        }
                    }
                }
            )

        case .unifiedImport:
            UnifiedImportPreviewSheet(
                store: container.importStore,
                onOpenCompletedSong: { songId in
                    router.activeSheet = nil
                    router.push(.songDetail(songId: songId, tab: .home, targetId: nil))
                }
            )

        case .quickExport:
            QuickExportSheet(
                songs: container.libraryStore.state.songs,
                onSelectSong: { songId in
                    router.activeSheet = nil
                    router.push(.export(songId: songId, takeId: nil))
                }
            )

        case .setSongReminder(let song):
            SetSongReminderSheet(
                song: song,
                nudgesStore: container.nudgesStore
            )
        }
    }

    private static func matchingReminder(
        in reminders: [ReminderItem],
        songId: String,
        takeId: String?
    ) -> ReminderItem? {
        if let takeId {
            return reminders.first { $0.targetTakeId == takeId && !$0.isRead }
                ?? reminders.first { $0.targetTakeId == takeId }
        }
        guard !songId.isEmpty else { return nil }
        return reminders.first { $0.targetSongId == songId && $0.targetTakeId == nil && !$0.isRead }
            ?? reminders.first { $0.targetSongId == songId && !$0.isRead }
            ?? reminders.first { $0.targetSongId == songId && $0.targetTakeId == nil }
            ?? reminders.first { $0.targetSongId == songId }
    }
}

private struct SetSongReminderSheet: View {
    @Environment(\.semanticColors) private var colors
    @Environment(\.dismiss) private var dismiss

    let song: Song
    let nudgesStore: NudgesStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Remind me")
                            .font(SongPadFonts.heading(size: 19, relativeTo: .title3))
                            .foregroundStyle(colors.text)
                            .accessibilityAddTraits(.isHeader)
                        Text(song.name)
                            .font(SongPadFonts.bodySmall)
                            .foregroundStyle(colors.textSecondary)
                    }
                    Spacer()
                    IconAction(systemImage: "xmark", accessibilityLabel: "Close") {
                        dismiss()
                    }
                }

                SheetOptionGroup {
                    ForEach(ReminderPreset.allCases, id: \.self) { preset in
                        SheetOptionRow(
                            label: preset.label,
                            leadingSystemImage: "bell",
                            grouped: true,
                            showTopDivider: preset != ReminderPreset.allCases.first
                        ) {
                            Task {
                                _ = await nudgesStore.createReminder(
                                    title: "Reminder: \"\(song.name)\"",
                                    preset: preset,
                                    songId: song.id
                                )
                                dismiss()
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, 18)
            .padding(.bottom, 28)
        }
        .background(colors.bg.ignoresSafeArea())
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Radii.sheet)
    }
}

private struct KeyboardVisibilityObserver: ViewModifier {
    @Binding var isKeyboardVisible: Bool

    func body(content: Content) -> some View {
        #if canImport(UIKit)
        content
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                if !isKeyboardVisible {
                    isKeyboardVisible = true
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                if isKeyboardVisible {
                    isKeyboardVisible = false
                }
            }
        #else
        content
        #endif
    }
}

private extension ReminderItem {
    func toSheetItem() -> ReminderSheetItem {
        ReminderSheetItem(
            id: id,
            songId: targetSongId ?? "",
            songTitle: title,
            dueLabel: body,
            isDue: isDue,
            isRead: isRead,
            presetLabel: preset?.label,
            takeId: targetTakeId,
            takeTitle: nil
        )
    }
}
