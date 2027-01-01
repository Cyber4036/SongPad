import Foundation
import GRDB
import SongPadModel

public final class ExportSourceResolverImpl: ExportSourceResolver, @unchecked Sendable {
    private let db: SongPadDatabase

    public init(db: SongPadDatabase) {
        self.db = db
    }

    public func resolve(takeId: String) async -> Result<ExportSource, DomainException> {
        await catchDataError {
            try await db.dbWriter.read { database in
                guard let take = try TakeRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM take WHERE id = ? AND deleted = 0",
                    arguments: [takeId]
                ) else {
                    throw DomainException(DataError.notFound(entity: "Take", id: takeId))
                }
                guard let asset = try AudioAssetRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM audio_asset WHERE take_id = ? AND deleted = 0",
                    arguments: [takeId]
                ) else {
                    throw DomainException(DataError.notFound(entity: "AudioAsset", id: takeId))
                }
                let isLossless = asset.mimeType == AudioFormat.mimeFlac
                    || asset.mimeType == AudioFormat.mimeRawPcm
                    || asset.mimeType == AudioFormat.mimeWav
                return ExportSource(
                    takeId: takeId,
                    relativePath: asset.relativePath,
                    mimeType: asset.mimeType,
                    isLossless: isLossless,
                    durationMs: take.durationMs,
                    byteSize: asset.byteSize
                )
            }
        }
    }
}
