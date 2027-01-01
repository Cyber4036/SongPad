import Foundation
import SongPadModel

public final class FakeSongRepository: SongRepository, @unchecked Sendable {
    public let store: InMemoryStore

    public init(store: InMemoryStore = InMemoryStore()) {
        self.store = store
    }

    public func observeSongs(filter: SongFilter) -> AsyncStream<[Song]> {
        let store = self.store
        return combineSnapshotStreams(
            observing: [
                { AsyncStream { c in let t = Task { for await _ in store.songs.stream() { c.yield(()) } }; c.onTermination = { _ in t.cancel() } } },
                { AsyncStream { c in let t = Task { for await _ in store.takes.stream() { c.yield(()) } }; c.onTermination = { _ in t.cancel() } } },
                { AsyncStream { c in let t = Task { for await _ in store.documents.stream() { c.yield(()) } }; c.onTermination = { _ in t.cancel() } } },
            ],
            snapshot: {
                let songs = store.songs.value
                let takes = store.takes.value
                let docs = store.documents.value
                return songs.values
                    .filter { !$0.meta.deleted && SongStatusTransitions.matches(status: $0.status, favorite: $0.isFavorite, filter: filter) }
                    .map { s in
                        let tCount = takes.values.filter { $0.songId == s.id && !$0.meta.deleted }.count
                        let lCount = docs[s.id]?.sections.count ?? 0
                        var copy = s
                        copy.takeCount = tCount
                        copy.sectionCount = lCount
                        return copy
                    }
                    .sorted { $0.meta.updatedAt > $1.meta.updatedAt }
            }
        )
    }

    public func observeSong(songId: String) -> AsyncStream<SongDetail?> {
        let store = self.store
        return combineSnapshotStreams(
            observing: [
                { AsyncStream { c in let t = Task { for await _ in store.songs.stream() { c.yield(()) } }; c.onTermination = { _ in t.cancel() } } },
                { AsyncStream { c in let t = Task { for await _ in store.takes.stream() { c.yield(()) } }; c.onTermination = { _ in t.cancel() } } },
                { AsyncStream { c in let t = Task { for await _ in store.documents.stream() { c.yield(()) } }; c.onTermination = { _ in t.cancel() } } },
                { AsyncStream { c in let t = Task { for await _ in store.sectionDrafts.stream() { c.yield(()) } }; c.onTermination = { _ in t.cancel() } } },
                { AsyncStream { c in let t = Task { for await _ in store.notes.stream() { c.yield(()) } }; c.onTermination = { _ in t.cancel() } } },
            ],
            snapshot: {
                guard let song = store.songs.value[songId], !song.meta.deleted else { return nil }
                let takes = store.takes.value.values
                    .filter { $0.songId == songId && !$0.meta.deleted }
                    .sorted { $0.meta.createdAt > $1.meta.createdAt }
                let lyrics = store.documents.value[songId]?.withDrafts(store.sectionDrafts.value)
                let notes = store.notes.value.values
                    .filter { $0.songId == songId && !$0.meta.deleted }
                    .sorted { $0.meta.createdAt > $1.meta.createdAt }
                return SongDetail(song: song, takes: takes, lyrics: lyrics, notes: notes)
            }
        )
    }

    public func create(name: String, adoptTakeId: String?) async -> Result<Song, DomainException> {
        let now = store.clock.nowMillis()
        let song = Song(id: store.ids.newId(), name: name, status: .ongoing, isFavorite: false, meta: .create(now: now))
        store.songs.update { current in
            var copy = current
            copy[song.id] = song
            return copy
        }
        if let adoptTakeId {
            guard var take = store.takes.value[adoptTakeId] else {
                return domainFailure(DataError.notFound(entity: "Take", id: adoptTakeId))
            }
            take.songId = song.id
            take.meta = take.meta.touched(now: now)
            store.takes.update { current in
                var copy = current
                copy[adoptTakeId] = take
                return copy
            }
        }
        return .success(song)
    }

    public func setStatus(songId: String, status: SongStatus) async -> Result<Void, DomainException> {
        mutate(songId) { song in
            var copy = song
            copy.status = status
            return copy
        }
    }

    public func toggleFavorite(songId: String) async -> Result<Void, DomainException> {
        mutate(songId) { song in
            var copy = song
            copy.isFavorite = !song.isFavorite
            return copy
        }
    }

    public func softDelete(songId: String) async -> Result<Void, DomainException> {
        mutate(songId) { song in
            var copy = song
            copy.meta = song.meta.softDeleted(now: store.clock.nowMillis())
            return copy
        }
    }

    public func rename(songId: String, name: String) async -> Result<Void, DomainException> {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return domainFailure(DataError.invalidInput(reason: "Give the song a name."))
        }
        if await nameExists(trimmed, excludeId: songId) {
            return domainFailure(DataError.invalidInput(reason: "A song with that name already exists."))
        }
        return mutate(songId) { song in
            var copy = song
            copy.name = trimmed
            return copy
        }
    }

    public func getSong(songId: String) async -> Song? {
        guard let song = store.songs.value[songId], !song.meta.deleted else { return nil }
        return song
    }

    public func nameExists(_ name: String, excludeId: String?) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.songs.value.values.contains {
            !$0.meta.deleted
                && $0.name.compare(trimmed, options: .caseInsensitive) == .orderedSame
                && (excludeId == nil || $0.id != excludeId)
        }
    }

    private func mutate(_ songId: String, _ transform: (Song) -> Song) -> Result<Void, DomainException> {
        guard let existing = store.songs.value[songId] else {
            return domainFailure(DataError.notFound(entity: "Song", id: songId))
        }
        var updated = transform(existing)
        if !updated.meta.deleted {
            updated.meta = updated.meta.touched(now: store.clock.nowMillis())
        }
        store.songs.update { current in
            var copy = current
            copy[songId] = updated
            return copy
        }
        return .success(())
    }
}
