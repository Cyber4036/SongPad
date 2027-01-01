import Foundation

public final class RecoverTakeUseCase: Sendable {
    private let takes: any TakeRepository
    private let transcodes: any TranscodeScheduler
    private let clock: any Clock

    public init(
        takes: any TakeRepository,
        transcodes: any TranscodeScheduler,
        clock: any Clock
    ) {
        self.takes = takes
        self.transcodes = transcodes
        self.clock = clock
    }

    public func keep(_ orphan: OrphanedTake) async -> Result<Take, DomainException> {
        let name = await takes.nextDefaultNameForPrefix("Recovered take (\(recoveredOnLabel()))")
        let result = await takes.recoverOrphan(orphan, name: name)
        if case .success(let take) = result {
            transcodes.enqueue(takeId: take.id)
        }
        return result
    }

    public func discard(_ orphan: OrphanedTake) async -> Result<Void, DomainException> {
        await takes.hardDeleteOrphan(takeId: orphan.takeId)
    }

    private func recoveredOnLabel() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "MMM d"
        return formatter.string(from: Date(timeIntervalSince1970: Double(clock.nowMillis()) / 1000.0))
    }
}
