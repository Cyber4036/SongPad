import Foundation
import SongPadModel

public final class FakeExportSourceResolver: ExportSourceResolver, @unchecked Sendable {
    public let store: InMemoryStore

    public init(store: InMemoryStore = InMemoryStore()) {
        self.store = store
    }

    public func resolve(takeId: String) async -> Result<ExportSource, DomainException> {
        guard let take = store.takes.value[takeId] else {
            return domainFailure(DataError.notFound(entity: "Take", id: takeId))
        }
        guard let audio = take.audio else {
            return domainFailure(DataError.notFound(entity: "AudioAsset", id: takeId))
        }
        return .success(
            ExportSource(
                takeId: takeId,
                relativePath: audio.relativePath,
                mimeType: audio.mimeType,
                isLossless: audio.mimeType == AudioFormat.mimeFlac || audio.mimeType == AudioFormat.mimeRawPcm,
                durationMs: take.durationMs,
                byteSize: audio.byteSize
            )
        )
    }
}
