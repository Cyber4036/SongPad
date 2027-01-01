import Foundation
import Observation
import SongPadModel
import SongPadUI
import SwiftUI

/// Cold-start recovery coordinator for unfinished `.pcm.tmp` recordings (`>= 1,000 ms`).
/// Discards sub-second candidates (`< 1,000 ms`) automatically as noise via `TakeRepository`.
@MainActor
@Observable
public final class AudioRecoveryCoordinator {
    public enum Phase: Sendable, Equatable {
        case idle
        case prompt(orphans: [OrphanedTake])
        case restoring
        case restored(takes: [Take])
        case confirmDiscard(orphans: [OrphanedTake])
        case failed(message: String)
    }

    public private(set) var phase: Phase = .idle

    @ObservationIgnored private let takes: any TakeRepository
    @ObservationIgnored private let recoverTake: RecoverTakeUseCase

    public init(takes: any TakeRepository, recoverTake: RecoverTakeUseCase) {
        self.takes = takes
        self.recoverTake = recoverTake
    }

    public func scanForRecoverableOrphans() async {
        let found = await takes.findOrphaned()
        var recoverable: [OrphanedTake] = []
        for orphan in found {
            if orphan.isNoise {
                _ = await takes.hardDeleteOrphan(takeId: orphan.takeId)
            } else {
                if orphan.hasDbRow {
                    _ = await takes.markOrphaned(takeId: orphan.takeId)
                }
                recoverable.append(orphan)
            }
        }
        phase = recoverable.isEmpty ? .idle : .prompt(orphans: recoverable)
    }

    public func present(orphans: [OrphanedTake]) {
        let valid = orphans.filter { !$0.isNoise }
        phase = valid.isEmpty ? .idle : .prompt(orphans: valid)
    }

    public func keep(_ orphan: OrphanedTake) async {
        let remaining: [OrphanedTake]
        switch phase {
        case .prompt(let orphans), .confirmDiscard(let orphans):
            remaining = orphans.filter { $0.takeId != orphan.takeId }
        default:
            return
        }

        phase = .restoring
        switch await recoverTake.keep(orphan) {
        case .success(let take):
            if remaining.isEmpty {
                phase = .restored(takes: [take])
            } else {
                phase = .prompt(orphans: remaining)
            }
        case .failure(let error):
            phase = .failed(message: error.domainError.message)
        }
    }

    public func keepAll() async {
        let orphans: [OrphanedTake]
        switch phase {
        case .prompt(let list), .confirmDiscard(let list):
            orphans = list
        default:
            return
        }
        guard !orphans.isEmpty else {
            phase = .idle
            return
        }

        phase = .restoring
        var recovered: [Take] = []
        for orphan in orphans {
            switch await recoverTake.keep(orphan) {
            case .success(let take):
                recovered.append(take)
            case .failure(let error):
                phase = .failed(message: error.domainError.message)
                return
            }
        }
        phase = .restored(takes: recovered)
    }

    public func discard(_ orphan: OrphanedTake) async {
        let remaining: [OrphanedTake]
        switch phase {
        case .prompt(let orphans), .confirmDiscard(let orphans):
            remaining = orphans.filter { $0.takeId != orphan.takeId }
        default:
            return
        }

        _ = await recoverTake.discard(orphan)
        phase = remaining.isEmpty ? .idle : .prompt(orphans: remaining)
    }

    public func requestDiscardAll() {
        if case .prompt(let orphans) = phase {
            phase = .confirmDiscard(orphans: orphans)
        }
    }

    public func cancelDiscardAll() {
        if case .confirmDiscard(let orphans) = phase {
            phase = .prompt(orphans: orphans)
        }
    }

    public func confirmDiscardAll() async {
        guard case .confirmDiscard(let orphans) = phase else { return }
        for orphan in orphans {
            _ = await recoverTake.discard(orphan)
        }
        phase = .idle
    }

    public func dismiss() {
        phase = .idle
    }
}

/// Modal prompt sheet presenting cold-start recoverable recordings (`>= 1,000 ms`).
public struct AudioRecoveryPromptSheet: View {
    private enum DiscardDialogTarget: Equatable {
        case single(OrphanedTake)
        case all

        var title: String {
            switch self {
            case .single:
                return "Discard unfinished recording?"
            case .all:
                return "Discard all unfinished recordings?"
            }
        }

        var message: String {
            switch self {
            case .single:
                return "This unsaved audio cannot be recovered once deleted."
            case .all:
                return "All listed unsaved audio files will be permanently deleted."
            }
        }
    }

    @Environment(\.semanticColors) private var colors
    @Environment(\.dismiss) private var dismiss

    @Bindable private var coordinator: AudioRecoveryCoordinator
    private let onFinished: () -> Void

    @State private var discardTarget: DiscardDialogTarget?
    @State private var showDiscardDialog = false

    public init(
        coordinator: AudioRecoveryCoordinator,
        onFinished: @escaping () -> Void = {}
    ) {
        self.coordinator = coordinator
        self.onFinished = onFinished
    }

    public var body: some View {
        NavigationStack {
            Group {
                switch coordinator.phase {
                case .idle:
                    EmptyState(
                        systemImage: "waveform",
                        title: "Nothing to recover",
                        body: "All recordings are accounted for.",
                        actionLabel: "Done"
                    ) {
                        onFinished()
                        dismiss()
                    }
                case .prompt(let orphans), .confirmDiscard(let orphans):
                    RecoveryOrphanList(
                        orphans: orphans,
                        onKeep: { orphan in
                            Task { await coordinator.keep(orphan) }
                        },
                        onDiscard: { orphan in
                            discardTarget = .single(orphan)
                            showDiscardDialog = true
                        },
                        onKeepAll: {
                            Task { await coordinator.keepAll() }
                        },
                        onDiscardAll: {
                            coordinator.requestDiscardAll()
                        }
                    )
                case .restoring:
                    VStack(spacing: Spacing.md) {
                        ProgressView()
                            .tint(colors.accent)
                        Text("Restoring your recording…")
                            .font(SongPadFonts.bodyMedium)
                            .foregroundStyle(colors.textSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .restored(let takes):
                    EmptyState(
                        systemImage: "checkmark.circle",
                        title: takes.count == 1 ? "Recording recovered" : "\(takes.count) recordings recovered",
                        body: "Saved to Unfiled takes so you can listen or add them to a song.",
                        actionLabel: "Done"
                    ) {
                        coordinator.dismiss()
                        onFinished()
                        dismiss()
                    }
                case .failed(let message):
                    EmptyState(
                        systemImage: "exclamationmark.triangle",
                        title: "Couldn't recover recording",
                        body: message,
                        actionLabel: "Close"
                    ) {
                        coordinator.dismiss()
                        onFinished()
                        dismiss()
                    }
                }
            }
            .background(colors.bg)
            .navigationTitle("Unfinished recording")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Later") {
                        coordinator.dismiss()
                        onFinished()
                        dismiss()
                    }
                }
            }
            .onChange(of: coordinator.phase) { _, newPhase in
                if case .confirmDiscard = newPhase {
                    discardTarget = .all
                    showDiscardDialog = true
                } else if case .all = discardTarget {
                    discardTarget = nil
                    showDiscardDialog = false
                }
            }
            .onChange(of: showDiscardDialog) { _, isPresented in
                if !isPresented, let target = discardTarget {
                    discardTarget = nil
                    if case .all = target, case .confirmDiscard = coordinator.phase {
                        coordinator.cancelDiscardAll()
                    }
                }
            }
            .confirmationDialog(
                discardTarget?.title ?? "",
                isPresented: $showDiscardDialog,
                titleVisibility: .visible,
                presenting: discardTarget
            ) { target in
                switch target {
                case .single(let orphan):
                    Button("Discard", role: .destructive) {
                        discardTarget = nil
                        Task { await coordinator.discard(orphan) }
                    }
                    Button("Cancel", role: .cancel) {
                        discardTarget = nil
                    }
                case .all:
                    Button("Discard All", role: .destructive) {
                        discardTarget = nil
                        Task { await coordinator.confirmDiscardAll() }
                    }
                    Button("Cancel", role: .cancel) {
                        discardTarget = nil
                        coordinator.cancelDiscardAll()
                    }
                }
            } message: { target in
                Text(target.message)
            }
        }
    }
}

private struct RecoveryOrphanList: View {
    @Environment(\.semanticColors) private var colors

    let orphans: [OrphanedTake]
    let onKeep: (OrphanedTake) -> Void
    let onDiscard: (OrphanedTake) -> Void
    let onKeepAll: () -> Void
    let onDiscardAll: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {
                Text("SongPad found audio from an interrupted session. Keep what you want as an unfiled take, or discard it.")
                    .font(SongPadFonts.bodyMedium)
                    .foregroundStyle(colors.textSecondary)

                ForEach(orphans, id: \.id) { orphan in
                    OrphanRecoveryRow(
                        orphan: orphan,
                        onKeep: { onKeep(orphan) },
                        onDiscard: { onDiscard(orphan) }
                    )
                }

                if orphans.count > 1 {
                    HStack(spacing: Spacing.sm) {
                        SecondaryButton("Discard all", destructive: true, action: onDiscardAll)
                        Spacer()
                        PrimaryButton("Keep all", action: onKeepAll)
                    }
                    .padding(.top, Spacing.sm)
                }
            }
            .padding(Spacing.screen)
        }
    }
}

private struct OrphanRecoveryRow: View {
    @Environment(\.semanticColors) private var colors

    let orphan: OrphanedTake
    let onKeep: () -> Void
    let onDiscard: () -> Void

    private var sizeLabel: String {
        let kb = Double(orphan.byteSize) / 1024.0
        if kb >= 1024.0 {
            return String(format: "%.1f MB", kb / 1024.0)
        }
        return String(format: "%.0f KB", max(1, kb))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(spacing: 10) {
                Image(systemName: "waveform")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(colors.accent)
                    .frame(width: 36, height: 36)
                    .background(colors.accentSoft, in: Circle())
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Unfinished recording")
                        .font(SongPadFonts.titleSmall)
                        .foregroundStyle(colors.text)
                    Text("\(DurationFormat.mmss(orphan.durationMs)) · \(sizeLabel)")
                        .font(SongPadFonts.bodySmall)
                        .foregroundStyle(colors.textSecondary)
                }
                Spacer()
            }

            HStack(spacing: Spacing.sm) {
                SecondaryButton("Discard", destructive: true, compact: true, action: onDiscard)
                Spacer()
                PrimaryButton("Keep take", compact: true, action: onKeep)
            }
        }
        .padding(14)
        .background(colors.surface, in: RoundedRectangle(cornerRadius: Radii.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radii.md, style: .continuous)
                .strokeBorder(colors.divider, lineWidth: 1)
        }
    }
}
