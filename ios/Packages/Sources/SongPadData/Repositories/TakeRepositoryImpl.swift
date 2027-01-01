import Foundation
import GRDB
import SongPadModel

public final class TakeRepositoryImpl: TakeRepository, @unchecked Sendable {
    private let db: SongPadDatabase
    private let files: any TakeFileStore
    private let ids: any IdGenerator
    private let clock: any Clock

    public init(
        db: SongPadDatabase,
        files: any TakeFileStore,
        ids: any IdGenerator = UuidV7.shared,
        clock: any Clock = SystemClock.shared
    ) {
        self.db = db
        self.files = files
        self.ids = ids
        self.clock = clock
    }

    public func observeForSong(songId: String) -> AsyncStream<[Take]> {
        db.observeValues { database in
            let rows = try TakeRecord.fetchAll(
                database,
                sql: "SELECT * FROM take WHERE song_id = ? AND deleted = 0 ORDER BY created_at DESC",
                arguments: [songId]
            )
            return try Self.hydrateTakes(rows, in: database)
        }
    }

    public func observeUnassigned() -> AsyncStream<[Take]> {
        db.observeValues { database in
            let rows = try TakeRecord.fetchAll(
                database,
                sql: "SELECT * FROM take WHERE song_id IS NULL AND deleted = 0 ORDER BY created_at DESC"
            )
            return try Self.hydrateTakes(rows, in: database)
        }
    }

    public func observeTake(takeId: String) -> AsyncStream<Take?> {
        db.observeValues { database in
            guard let row = try TakeRecord.fetchOne(
                database,
                sql: "SELECT * FROM take WHERE id = ? AND deleted = 0",
                arguments: [takeId]
            ) else {
                return nil
            }
            let audio = try AudioAssetRecord.fetchOne(
                database,
                sql: "SELECT * FROM audio_asset WHERE take_id = ? AND deleted = 0",
                arguments: [takeId]
            )
            let midi = try MidiAssetRecord.fetchOne(
                database,
                sql: "SELECT * FROM midi_asset WHERE take_id = ? AND deleted = 0",
                arguments: [takeId]
            )
            return row.toDomain(audio: audio, midi: midi)
        }
    }

    public func getTake(takeId: String) async -> Take? {
        try? await db.dbWriter.read { database in
            guard let row = try TakeRecord.fetchOne(
                database,
                sql: "SELECT * FROM take WHERE id = ? AND deleted = 0",
                arguments: [takeId]
            ) else {
                return nil
            }
            let audio = try AudioAssetRecord.fetchOne(
                database,
                sql: "SELECT * FROM audio_asset WHERE take_id = ? AND deleted = 0",
                arguments: [takeId]
            )
            let midi = try MidiAssetRecord.fetchOne(
                database,
                sql: "SELECT * FROM midi_asset WHERE take_id = ? AND deleted = 0",
                arguments: [takeId]
            )
            return row.toDomain(audio: audio, midi: midi)
        }
    }

    public func commit(draft: TakeDraft) async -> Result<Take, DomainException> {
        let now = clock.nowMillis()
        let newSongId = draft.newSongName != nil ? ids.newId() : nil
        let audioId = ids.newId()
        return await catchDataError(defaultDetail: "commit failed") {
            try await db.dbWriter.write { database in
                var resolvedSongId = draft.songId
                if let newSongName = draft.newSongName, let generatedSongId = newSongId {
                    let song = SongRecord(
                        id: generatedSongId,
                        name: newSongName,
                        status: SongStatus.ongoing.rawValue,
                        isFavorite: 0,
                        sync: SyncFields.create(now: now)
                    )
                    try song.insert(database)
                    resolvedSongId = song.id
                } else if let existingSongId = resolvedSongId {
                    guard var existingSong = try SongRecord.fetchOne(
                        database,
                        sql: "SELECT * FROM song WHERE id = ? AND deleted = 0",
                        arguments: [existingSongId]
                    ) else {
                        throw DomainException(DataError.notFound(entity: "Song", id: existingSongId))
                    }
                    existingSong.sync = existingSong.sync.touched(now: now)
                    try existingSong.update(database)
                }

                let audioRecord = AudioAssetRecord(
                    id: audioId,
                    takeId: draft.takeId,
                    relativePath: draft.audio.relativePath,
                    mimeType: AudioFormat.mimeRawPcm,
                    sampleRate: AudioFormat.sampleRate,
                    bitDepth: AudioFormat.bitDepth,
                    byteSize: draft.audio.byteSize,
                    peaksPath: draft.audio.peaksPath,
                    sync: SyncFields.create(now: now)
                )
                let midiRecord = draft.midi.map {
                    MidiAssetRecord(
                        id: $0.id,
                        takeId: draft.takeId,
                        relativePath: $0.relativePath,
                        ppq: $0.ppq,
                        byteSize: $0.byteSize,
                        eventCount: $0.eventCount,
                        sync: SyncFields.create(now: now)
                    )
                }
                let takeRecord = TakeRecord(
                    id: draft.takeId,
                    songId: resolvedSongId,
                    name: draft.name,
                    type: draft.type.rawValue,
                    status: TakeStatus.transcoding.rawValue,
                    durationMs: draft.audio.durationMs,
                    audioAssetId: audioRecord.id,
                    midiAssetId: midiRecord?.id,
                    sync: SyncFields.create(now: now)
                )

                try Self.upsertTake(takeRecord, in: database)
                try Self.upsertAudioAsset(audioRecord, in: database)
                if let midiRecord {
                    try Self.upsertMidiAsset(midiRecord, in: database)
                }
                return takeRecord.toDomain(audio: audioRecord, midi: midiRecord)
            }
        }
    }

    public func assignToSong(takeId: String, songId: String) async -> Result<Void, DomainException> {
        await mutate(takeId: takeId) { row in
            row.songId = songId
        }
    }

    public func rename(takeId: String, name: String) async -> Result<Void, DomainException> {
        await mutate(takeId: takeId) { row in
            row.name = name
        }
    }

    public func softDelete(takeId: String) async -> Result<Void, DomainException> {
        let now = clock.nowMillis()
        return await catchDataError {
            try await db.dbWriter.write { database in
                guard var take = try TakeRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM take WHERE id = ? AND deleted = 0",
                    arguments: [takeId]
                ) else {
                    throw DomainException(DataError.notFound(entity: "Take", id: takeId))
                }
                take.sync = take.sync.softDeleted(now: now)
                try take.update(database)
            }
        }
    }

    public func findOrphaned() async -> [OrphanedTake] {
        let rows: [TakeRecord] = (try? await db.dbWriter.read { database in
            try TakeRecord.fetchAll(
                database,
                sql: "SELECT * FROM take WHERE (status = ? OR status = ?) AND deleted = 0",
                arguments: [TakeStatus.recording.rawValue, TakeStatus.orphaned.rawValue]
            )
        }) ?? []

        var known: [String: OrphanedTake] = [:]
        for row in rows {
            let tmpRel = TakePaths.pcmTmp(row.id)
            let pcmRel = TakePaths.pcm(row.id)
            let byteSize: Int64
            if files.exists(tmpRel) {
                byteSize = files.size(tmpRel)
            } else if files.exists(pcmRel) {
                byteSize = files.size(pcmRel)
            } else {
                continue
            }
            known[row.id] = OrphanedTake(
                takeId: row.id,
                relativePcmTmpPath: tmpRel,
                byteSize: byteSize,
                hasDbRow: true,
                hasEventsLog: files.exists(TakePaths.eventsLog(row.id)),
                songId: row.songId
            )
        }

        let allRowIds: Set<String> = Set(
            (try? await db.dbWriter.read { database in
                try String.fetchAll(database, sql: "SELECT id FROM take")
            }) ?? []
        )

        let fm = FileManager.default
        for dir in files.listTakeDirs() {
            let takeId = dir.lastPathComponent
            if allRowIds.contains(takeId) || known[takeId] != nil {
                continue
            }
            let tmpURL = dir.appendingPathComponent(TakePaths.audioPcmTmp, isDirectory: false)
            if fm.fileExists(atPath: tmpURL.path) {
                let attrs = try? fm.attributesOfItem(atPath: tmpURL.path)
                let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                let eventsURL = dir.appendingPathComponent(TakePaths.eventsLog, isDirectory: false)
                known[takeId] = OrphanedTake(
                    takeId: takeId,
                    relativePcmTmpPath: TakePaths.pcmTmp(takeId),
                    byteSize: size,
                    hasDbRow: false,
                    hasEventsLog: fm.fileExists(atPath: eventsURL.path),
                    songId: nil
                )
            }
        }

        return known.values.filter { !$0.isNoise }
    }

    public func markTranscoded(
        takeId: String,
        storedRelativePath: String,
        mimeType: String,
        byteSize: Int64
    ) async -> Result<Void, DomainException> {
        let now = clock.nowMillis()
        return await catchDataError {
            try await db.dbWriter.write { database in
                guard var take = try TakeRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM take WHERE id = ? AND deleted = 0",
                    arguments: [takeId]
                ) else {
                    throw DomainException(DataError.notFound(entity: "Take", id: takeId))
                }
                take.status = TakeStatus.ready.rawValue
                take.sync = take.sync.touched(now: now)
                try take.update(database)

                if var audio = try AudioAssetRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM audio_asset WHERE take_id = ? AND deleted = 0",
                    arguments: [takeId]
                ) {
                    audio.relativePath = storedRelativePath
                    audio.mimeType = mimeType
                    audio.byteSize = byteSize
                    audio.sync = audio.sync.touched(now: now)
                    try audio.update(database)
                }
            }
        }
    }

    public func markFailed(takeId: String) async -> Result<Void, DomainException> {
        await mutate(takeId: takeId) { row in
            row.status = TakeStatus.failed.rawValue
        }
    }

    public func markOrphaned(takeId: String) async -> Result<Void, DomainException> {
        await mutate(takeId: takeId) { row in
            row.status = TakeStatus.orphaned.rawValue
        }
    }

    public func recoverOrphan(_ orphan: OrphanedTake, name: String) async -> Result<Take, DomainException> {
        guard files.commitPcm(takeId: orphan.takeId) else {
            return domainFailure(DataError.io(detail: "Could not commit the recovered audio file."))
        }
        let pcmRel = TakePaths.pcm(orphan.takeId)
        let pcmBytes = files.size(pcmRel)
        let now = clock.nowMillis()
        let newAudioId = ids.newId()

        return await catchDataError(defaultDetail: "recovery failed") {
            try await db.dbWriter.write { database in
                let existing = try TakeRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM take WHERE id = ?",
                    arguments: [orphan.takeId]
                )
                let frames = AudioFormat.framesForBytes(pcmBytes)
                var audioRecord: AudioAssetRecord
                if var existingAudio = try AudioAssetRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM audio_asset WHERE take_id = ?",
                    arguments: [orphan.takeId]
                ) {
                    existingAudio.relativePath = pcmRel
                    existingAudio.byteSize = pcmBytes
                    existingAudio.mimeType = AudioFormat.mimeRawPcm
                    existingAudio.sync = SyncFields.create(now: now)
                    audioRecord = existingAudio
                } else {
                    audioRecord = AudioAssetRecord(
                        id: newAudioId,
                        takeId: orphan.takeId,
                        relativePath: pcmRel,
                        mimeType: AudioFormat.mimeRawPcm,
                        sampleRate: AudioFormat.sampleRate,
                        bitDepth: AudioFormat.bitDepth,
                        byteSize: pcmBytes,
                        peaksPath: nil,
                        sync: SyncFields.create(now: now)
                    )
                }

                var takeRecord = existing ?? TakeRecord(
                    id: orphan.takeId,
                    songId: orphan.songId,
                    name: name,
                    type: TakeType.voice.rawValue,
                    status: TakeStatus.transcoding.rawValue,
                    durationMs: 0,
                    audioAssetId: nil,
                    midiAssetId: nil,
                    sync: SyncFields.create(now: now)
                )
                takeRecord.status = TakeStatus.transcoding.rawValue
                takeRecord.durationMs = AudioFormat.framesToMs(frames)
                takeRecord.audioAssetId = audioRecord.id
                var repairedSync = existing?.sync ?? SyncFields.create(now: now)
                repairedSync.deleted = 0
                repairedSync.deletedAt = nil
                takeRecord.sync = repairedSync.touched(now: now)

                try Self.upsertTake(takeRecord, in: database)
                try Self.upsertAudioAsset(audioRecord, in: database)

                let midiRecord = try MidiAssetRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM midi_asset WHERE take_id = ? AND deleted = 0",
                    arguments: [orphan.takeId]
                )
                return takeRecord.toDomain(audio: audioRecord, midi: midiRecord)
            }
        }
    }

    public func hardDeleteOrphan(takeId: String) async -> Result<Void, DomainException> {
        let result = await catchDataError {
            try await db.dbWriter.write { database in
                try database.execute(sql: "DELETE FROM take WHERE id = ?", arguments: [takeId])
            }
        }
        if case .success = result {
            _ = files.deleteTakeFiles(takeId: takeId)
        }
        return result
    }

    public func duplicate(takeId: String) async -> Result<Take, DomainException> {
        let fetched: (TakeRecord, AudioAssetRecord?, MidiAssetRecord?)? = try? await db.dbWriter.read { database in
            guard let src = try TakeRecord.fetchOne(
                database,
                sql: "SELECT * FROM take WHERE id = ? AND deleted = 0",
                arguments: [takeId]
            ) else {
                return nil
            }
            let audio = try AudioAssetRecord.fetchOne(
                database,
                sql: "SELECT * FROM audio_asset WHERE take_id = ? AND deleted = 0",
                arguments: [takeId]
            )
            let midi = try MidiAssetRecord.fetchOne(
                database,
                sql: "SELECT * FROM midi_asset WHERE take_id = ? AND deleted = 0",
                arguments: [takeId]
            )
            return (src, audio, midi)
        }

        guard let (src, srcAudio, srcMidi) = fetched else {
            return domainFailure(DataError.notFound(entity: "Take", id: takeId))
        }

        let newTakeId = ids.newId()
        let now = clock.nowMillis()
        files.takeDir(takeId: newTakeId)
        let fm = FileManager.default

        var newAudio: AudioAssetRecord?
        if let srcAudio {
            let srcURL = files.fileURL(for: srcAudio.relativePath)
            let fileName = srcURL.lastPathComponent
            let dstRel = "\(TakePaths.takeDir(newTakeId))/\(fileName)"
            let dstURL = files.fileURL(for: dstRel)
            if fm.fileExists(atPath: srcURL.path) {
                try? fm.removeItem(at: dstURL)
                try? fm.copyItem(at: srcURL, to: dstURL)
            }
            var dstPeaksRel: String?
            if let peaksPath = srcAudio.peaksPath {
                let srcPeaksURL = files.fileURL(for: peaksPath)
                if fm.fileExists(atPath: srcPeaksURL.path) {
                    let np = TakePaths.peaks(newTakeId)
                    let dstPeaksURL = files.fileURL(for: np)
                    try? fm.removeItem(at: dstPeaksURL)
                    try? fm.copyItem(at: srcPeaksURL, to: dstPeaksURL)
                    dstPeaksRel = np
                }
            }
            newAudio = AudioAssetRecord(
                id: ids.newId(),
                takeId: newTakeId,
                relativePath: dstRel,
                mimeType: srcAudio.mimeType,
                sampleRate: srcAudio.sampleRate,
                bitDepth: srcAudio.bitDepth,
                byteSize: srcAudio.byteSize,
                peaksPath: dstPeaksRel,
                sync: SyncFields.create(now: now)
            )
        }

        var newMidi: MidiAssetRecord?
        if let srcMidi {
            let srcMidiURL = files.fileURL(for: srcMidi.relativePath)
            let dstRel = TakePaths.midi(newTakeId)
            let dstMidiURL = files.fileURL(for: dstRel)
            if fm.fileExists(atPath: srcMidiURL.path) {
                try? fm.removeItem(at: dstMidiURL)
                try? fm.copyItem(at: srcMidiURL, to: dstMidiURL)
            }
            newMidi = MidiAssetRecord(
                id: ids.newId(),
                takeId: newTakeId,
                relativePath: dstRel,
                ppq: srcMidi.ppq,
                byteSize: srcMidi.byteSize,
                eventCount: srcMidi.eventCount,
                sync: SyncFields.create(now: now)
            )
        }

        let copyTake = TakeRecord(
            id: newTakeId,
            songId: src.songId,
            name: "\(src.name) (copy)",
            type: src.type,
            status: src.status,
            durationMs: src.durationMs,
            audioAssetId: newAudio?.id,
            midiAssetId: newMidi?.id,
            sync: SyncFields.create(now: now)
        )

        let audioToSave = newAudio
        let midiToSave = newMidi
        return await catchDataError(defaultDetail: "duplicate failed") {
            try await db.dbWriter.write { database in
                try copyTake.insert(database)
                if let audioToSave {
                    try Self.upsertAudioAsset(audioToSave, in: database)
                }
                if let midiToSave {
                    try Self.upsertMidiAsset(midiToSave, in: database)
                }
                if let songId = src.songId,
                   var song = try SongRecord.fetchOne(
                       database,
                       sql: "SELECT * FROM song WHERE id = ? AND deleted = 0",
                       arguments: [songId]
                   ) {
                    song.sync = song.sync.touched(now: now)
                    try song.update(database)
                }
                return copyTake.toDomain(audio: audioToSave, midi: midiToSave)
            }
        }
    }

    public func nextDefaultName(type: TakeType) async -> String {
        let names = (try? await db.dbWriter.read { database in
            try String.fetchAll(database, sql: "SELECT name FROM take WHERE deleted = 0")
        }) ?? []
        return AutoIncrementNaming.nextName(
            prefix: AutoIncrementNaming.takePrefix(type),
            existingNames: names
        )
    }

    public func nextDefaultNameForPrefix(_ prefix: String) async -> String {
        let names = (try? await db.dbWriter.read { database in
            try String.fetchAll(database, sql: "SELECT name FROM take WHERE deleted = 0")
        }) ?? []
        return AutoIncrementNaming.nextName(prefix: prefix, existingNames: names)
    }

    private func mutate(
        takeId: String,
        _ transform: @escaping @Sendable (inout TakeRecord) -> Void
    ) async -> Result<Void, DomainException> {
        let now = clock.nowMillis()
        return await catchDataError {
            try await db.dbWriter.write { database in
                guard var take = try TakeRecord.fetchOne(
                    database,
                    sql: "SELECT * FROM take WHERE id = ? AND deleted = 0",
                    arguments: [takeId]
                ) else {
                    throw DomainException(DataError.notFound(entity: "Take", id: takeId))
                }
                transform(&take)
                take.sync = take.sync.touched(now: now)
                try take.update(database)
            }
        }
    }

    static func hydrateTakes(_ rows: [TakeRecord], in database: Database) throws -> [Take] {
        guard !rows.isEmpty else { return [] }
        let takeIds = rows.map(\.id)
        let placeholders = Array(repeating: "?", count: takeIds.count).joined(separator: ", ")
        let args = StatementArguments(takeIds)

        let audios = try AudioAssetRecord.fetchAll(
            database,
            sql: "SELECT * FROM audio_asset WHERE take_id IN (\(placeholders)) AND deleted = 0",
            arguments: args
        )
        let midis = try MidiAssetRecord.fetchAll(
            database,
            sql: "SELECT * FROM midi_asset WHERE take_id IN (\(placeholders)) AND deleted = 0",
            arguments: args
        )
        let audioByTake = Dictionary(uniqueKeysWithValues: audios.map { ($0.takeId, $0) })
        let midiByTake = Dictionary(uniqueKeysWithValues: midis.map { ($0.takeId, $0) })
        return rows.map { $0.toDomain(audio: audioByTake[$0.id], midi: midiByTake[$0.id]) }
    }

    private static func upsertTake(_ record: TakeRecord, in database: Database) throws {
        if try TakeRecord.exists(database, key: record.id) {
            try record.update(database)
        } else {
            try record.insert(database)
        }
    }

    private static func upsertAudioAsset(_ record: AudioAssetRecord, in database: Database) throws {
        if let existing = try AudioAssetRecord.fetchOne(
            database,
            sql: "SELECT * FROM audio_asset WHERE id = ? OR take_id = ?",
            arguments: [record.id, record.takeId]
        ) {
            if existing.id != record.id {
                try database.execute(sql: "DELETE FROM audio_asset WHERE id = ?", arguments: [existing.id])
                try record.insert(database)
            } else {
                try record.update(database)
            }
        } else {
            try record.insert(database)
        }
    }

    private static func upsertMidiAsset(_ record: MidiAssetRecord, in database: Database) throws {
        if let existing = try MidiAssetRecord.fetchOne(
            database,
            sql: "SELECT * FROM midi_asset WHERE id = ? OR take_id = ?",
            arguments: [record.id, record.takeId]
        ) {
            if existing.id != record.id {
                try database.execute(sql: "DELETE FROM midi_asset WHERE id = ?", arguments: [existing.id])
                try record.insert(database)
            } else {
                try record.update(database)
            }
        } else {
            try record.insert(database)
        }
    }
}
