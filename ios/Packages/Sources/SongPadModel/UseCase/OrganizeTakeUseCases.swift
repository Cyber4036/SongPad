import Foundation

public final class CreateSongFromTakeUseCase: Sendable {
    public static let maxName = 120

    private let songs: any SongRepository

    public init(songs: any SongRepository) {
        self.songs = songs
    }

    public func invoke(name: String, takeId: String?) async -> Result<Song, DomainException> {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return domainFailure(DataError.invalidInput(reason: "Give the song a name."))
        }
        if trimmed.count > Self.maxName {
            return domainFailure(DataError.invalidInput(reason: "Song names are limited to \(Self.maxName) characters."))
        }
        if await songs.nameExists(trimmed, excludeId: nil) {
            return domainFailure(DataError.invalidInput(reason: "A song with that name already exists."))
        }
        return await songs.create(name: trimmed, adoptTakeId: takeId)
    }
}

public final class AssignTakeToSongUseCase: Sendable {
    private let takes: any TakeRepository
    private let songs: any SongRepository

    public init(takes: any TakeRepository, songs: any SongRepository) {
        self.takes = takes
        self.songs = songs
    }

    public func invoke(takeId: String, songId: String) async -> Result<Void, DomainException> {
        guard await songs.getSong(songId: songId) != nil else {
            return domainFailure(DataError.notFound(entity: "Song", id: songId))
        }
        return await takes.assignToSong(takeId: takeId, songId: songId)
    }
}

public final class RenameTakeUseCase: Sendable {
    private let takes: any TakeRepository

    public init(takes: any TakeRepository) {
        self.takes = takes
    }

    public func invoke(takeId: String, name: String) async -> Result<Void, DomainException> {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return domainFailure(DataError.invalidInput(reason: "A take needs a name."))
        }
        return await takes.rename(takeId: takeId, name: trimmed)
    }
}

public final class CreateSongFromLyricsUseCase: Sendable {
    private let songs: any SongRepository
    private let lyrics: any LyricsRepository

    public init(songs: any SongRepository, lyrics: any LyricsRepository) {
        self.songs = songs
        self.lyrics = lyrics
    }

    public func invoke(name: String, documentId: String) async -> Result<Song, DomainException> {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return domainFailure(DataError.invalidInput(reason: "Give the song a name."))
        }
        if trimmed.count > CreateSongFromTakeUseCase.maxName {
            return domainFailure(DataError.invalidInput(reason: "Song names are limited to \(CreateSongFromTakeUseCase.maxName) characters."))
        }
        if await songs.nameExists(trimmed, excludeId: nil) {
            return domainFailure(DataError.invalidInput(reason: "A song with that name already exists."))
        }
        let songResult = await songs.create(name: trimmed, adoptTakeId: nil)
        let song: Song
        switch songResult {
        case .success(let created):
            song = created
        case .failure(let error):
            return .failure(error)
        }
        if case .failure(let error) = await lyrics.assignToSong(documentId: documentId, songId: song.id) {
            return .failure(error)
        }
        return .success(song)
    }
}

public final class AssignLyricsToSongUseCase: Sendable {
    private let lyrics: any LyricsRepository
    private let songs: any SongRepository

    public init(lyrics: any LyricsRepository, songs: any SongRepository) {
        self.lyrics = lyrics
        self.songs = songs
    }

    public func invoke(documentId: String, songId: String) async -> Result<Void, DomainException> {
        guard await songs.getSong(songId: songId) != nil else {
            return domainFailure(DataError.notFound(entity: "Song", id: songId))
        }
        return await lyrics.assignToSong(documentId: documentId, songId: songId)
    }
}
