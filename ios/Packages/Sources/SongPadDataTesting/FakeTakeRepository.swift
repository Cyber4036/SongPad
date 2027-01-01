import Foundation
import SongPadModel

public final class FakeTakeRepository: TakeRepository, @unchecked Sendable {
    public let store: InMemoryStore
    private let lock = NSLock()
    private var _failCommitWith: (any DomainError)?
    private var _orphans: [OrphanedTake] = []
    private var _hardDeleted: [String] = []

    public init(store: InMemoryStore = InMemoryStore()) {
        self.store = store
    }

    public var failCommitWith: (any DomainError)? {
        get { lock.lock(); defer { lock.unlock() }; return _failCommitWith }
        set { lock.lock(); _failCommitWith = newValue; lock.unlock() }
    }

    public var orphans: [OrphanedTake] {
        get { lock.lock(); defer { lock.unlock() }; return _orphans }
        set { lock.lock(); _orphans = newValue; lock.unlock() }
    }

    public var hardDeleted: [String] {
        get { lock.lock(); defer { lock.unlock() }; return _hardDeleted }
        set { lock.lock(); _hardDeleted = newValue; lock.unlock() }
    }

    public func observeForSong(songId: String) -> AsyncStream<[Take]> {
        mapChannel(store.takes) { map in
            map.values
                .filter { $0.songId == songId && !$0.meta.deleted }
                .sorted { $0.meta.createdAt > $1.meta.createdAt }
        }
    }

    public func observeUnassigned() -> AsyncStream<[Take]> {
        mapChannel(store.takes) { map in
            map.values
                .filter { $0.songId == nil && !$0.meta.deleted }
                .sorted { $0.meta.createdAt > $1.meta.createdAt }
        }
    }

    public func observeTake(takeId: String) -> AsyncStream<Take?> {
        mapChannel(store.takes) { map in
            guard let take = map[takeId], !take.meta.deleted else { return nil }
            return take
        }
    }

    public func getTake(takeId: String) async -> Take? {
        guard let take = store.takes.value[takeId], !take.meta.deleted else { return nil }
        return take
    }

    public func commit(draft: TakeDraft) async -> Result<Take, DomainException> {
        if let err = failCommitWith {
            return domainFailure(err)
        }
        let now = store.clock.nowMillis()
        var songId = draft.songId
        if let newSongName = draft.newSongName {
            let song = Song(id: store.ids.newId(), name: newSongName, status: .ongoing, isFavorite: false, meta: .create(now: now))
            store.songs.update { current in
                var copy = current
                copy[song.id] = song
                return copy
            }
            songId = song.id
        }
        let audio = AudioAsset(
            id: store.ids.newId(),
            takeId: draft.takeId,
            relativePath: draft.audio.relativePath,
            mimeType: AudioFormat.mimeRawPcm,
            sampleRate: AudioFormat.sampleRate,
            bitDepth: AudioFormat.bitDepth,
            byteSize: draft.audio.byteSize,
            peaksPath: draft.audio.peaksPath
        )
        let take = Take(
            id: draft.takeId,
            songId: songId,
            name: draft.name,
            type: draft.type,
            status: .transcoding,
            durationMs: draft.audio.durationMs,
            audio: audio,
            midi: draft.midi,
            meta: .create(now: now)
        )
        store.takes.update { current in
            var copy = current
            copy[take.id] = take
            return copy
        }
        return .success(take)
    }

    public func assignToSong(takeId: String, songId: String) async -> Result<Void, DomainException> {
        mutate(takeId) { take in
            var copy = take
            copy.songId = songId
            return copy
        }
    }

    public func rename(takeId: String, name: String) async -> Result<Void, DomainException> {
        mutate(takeId) { take in
            var copy = take
            copy.name = name
            return copy
        }
    }

    public func softDelete(takeId: String) async -> Result<Void, DomainException> {
        mutate(takeId) { take in
            var copy = take
            copy.meta = take.meta.softDeleted(now: store.clock.nowMillis())
            return copy
        }
    }

    public func findOrphaned() async -> [OrphanedTake] {
        orphans
    }

    public func markTranscoded(
        takeId: String,
        storedRelativePath: String,
        mimeType: String,
        byteSize: Int64
    ) async -> Result<Void, DomainException> {
        mutate(takeId) { take in
            var copy = take
            copy.status = .ready
            if var audio = copy.audio {
                audio.relativePath = storedRelativePath
                audio.mimeType = mimeType
                audio.byteSize = byteSize
                copy.audio = audio
            }
            return copy
        }
    }

    public func markFailed(takeId: String) async -> Result<Void, DomainException> {
        mutate(takeId) { take in
            var copy = take
            copy.status = .failed
            return copy
        }
    }

    public func markOrphaned(takeId: String) async -> Result<Void, DomainException> {
        mutate(takeId) { take in
            var copy = take
            copy.status = .orphaned
            return copy
        }
    }

    public func recoverOrphan(_ orphan: OrphanedTake, name: String) async -> Result<Take, DomainException> {
        lock.lock()
        _orphans.removeAll { $0 == orphan }
        lock.unlock()
        let now = store.clock.nowMillis()
        let audio = AudioAsset(
            id: store.ids.newId(),
            takeId: orphan.takeId,
            relativePath: TakePaths.pcm(orphan.takeId),
            mimeType: AudioFormat.mimeRawPcm,
            sampleRate: AudioFormat.sampleRate,
            bitDepth: AudioFormat.bitDepth,
            byteSize: orphan.byteSize,
            peaksPath: nil
        )
        let take = Take(
            id: orphan.takeId,
            songId: orphan.songId,
            name: name,
            type: .voice,
            status: .transcoding,
            durationMs: orphan.durationMs,
            audio: audio,
            midi: nil,
            meta: .create(now: now)
        )
        store.takes.update { current in
            var copy = current
            copy[take.id] = take
            return copy
        }
        return .success(take)
    }

    public func hardDeleteOrphan(takeId: String) async -> Result<Void, DomainException> {
        lock.lock()
        _orphans.removeAll { $0.takeId == takeId }
        _hardDeleted.append(takeId)
        lock.unlock()
        store.takes.update { current in
            var copy = current
            copy.removeValue(forKey: takeId)
            return copy
        }
        return .success(())
    }

    public func duplicate(takeId: String) async -> Result<Take, DomainException> {
        guard let src = store.takes.value[takeId], !src.meta.deleted else {
            return domainFailure(DataError.notFound(entity: "Take", id: takeId))
        }
        let now = store.clock.nowMillis()
        let newId = store.ids.newId()
        let copiedAudio = src.audio.map { a in
            AudioAsset(
                id: store.ids.newId(),
                takeId: newId,
                relativePath: a.relativePath,
                mimeType: a.mimeType,
                sampleRate: a.sampleRate,
                bitDepth: a.bitDepth,
                byteSize: a.byteSize,
                peaksPath: a.peaksPath
            )
        }
        let copiedMidi = src.midi.map { m in
            MidiAsset(
                id: store.ids.newId(),
                takeId: newId,
                relativePath: m.relativePath,
                ppq: m.ppq,
                byteSize: m.byteSize,
                eventCount: m.eventCount
            )
        }
        let copy = Take(
            id: newId,
            songId: src.songId,
            name: "\(src.name) (copy)",
            type: src.type,
            status: src.status,
            durationMs: src.durationMs,
            audio: copiedAudio,
            midi: copiedMidi,
            meta: .create(now: now)
        )
        store.takes.update { current in
            var next = current
            next[copy.id] = copy
            return next
        }
        return .success(copy)
    }

    public func nextDefaultName(type: TakeType) async -> String {
        AutoIncrementNaming.nextName(
            prefix: AutoIncrementNaming.takePrefix(type),
            existingNames: store.takes.value.values.filter { !$0.meta.deleted }.map(\.name)
        )
    }

    public func nextDefaultNameForPrefix(_ prefix: String) async -> String {
        AutoIncrementNaming.nextName(
            prefix: prefix,
            existingNames: store.takes.value.values.filter { !$0.meta.deleted }.map(\.name)
        )
    }

    private func mutate(_ takeId: String, _ transform: (Take) -> Take) -> Result<Void, DomainException> {
        guard let existing = store.takes.value[takeId] else {
            return domainFailure(DataError.notFound(entity: "Take", id: takeId))
        }
        var updated = transform(existing)
        if !updated.meta.deleted {
            updated.meta = updated.meta.touched(now: store.clock.nowMillis())
        }
        store.takes.update { current in
            var copy = current
            copy[takeId] = updated
            return copy
        }
        return .success(())
    }
}
