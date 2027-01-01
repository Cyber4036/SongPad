import Foundation
import SongPadModel

/// Runs once at app launch, off the main thread, to discover interrupted/crashed recordings.
/// Discards candidates shorter than `AudioFormat.minRecoverableMs` (1,000 ms) as noise,
/// marks surviving DB rows as `ORPHANED`, and exposes a single non-blocking `RecoveryState`.
public final class AudioRecoveryManager: @unchecked Sendable {
    public enum RecoveryState: Sendable, Equatable, Hashable {
        case none
        case prompt(orphans: [OrphanedTake])
        case restoring
        case restored(takeIds: [String])
        case discardConfirm(orphans: [OrphanedTake])
    }

    private let takes: any TakeRepository
    private let stateChannel = CurrentValueChannel<RecoveryState>(.none)
    private let opMutex = AsyncOperationMutex()
    private let lock = NSLock()
    private var scanned = false

    public var stateStream: AsyncStream<RecoveryState> { stateChannel.stream() }
    public var currentState: RecoveryState { stateChannel.value }

    public init(takes: any TakeRepository) {
        self.takes = takes
    }

    public func scanOnce() async {
        await opMutex.withLockAsync {
            if !claimFirstScan() { return }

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

            stateChannel.value = recoverable.isEmpty ? .none : .prompt(orphans: recoverable)
        }
    }

    public func setState(_ state: RecoveryState) {
        stateChannel.value = state
    }

    public func clear() {
        stateChannel.value = .none
    }

    private func claimFirstScan() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if scanned { return false }
        scanned = true
        return true
    }
}
