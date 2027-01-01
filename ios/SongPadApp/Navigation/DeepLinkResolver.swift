import FeatureSong
import Foundation
import SongPadModel

public enum DeepLinkResolution: Equatable, Sendable {
    case library
    case route(AppRoute)
    case stagedImport
}

/// Resolves `songpad://song/{id}`, `songpad://take/{id}` (falling back to Library when deleted or unfiled),
/// `songpad://library`, and `songpad://import`.
public final class DeepLinkResolver: Sendable {
    private let songs: any SongRepository
    private let takes: any TakeRepository

    public init(songs: any SongRepository, takes: any TakeRepository) {
        self.songs = songs
        self.takes = takes
    }

    public func resolve(url: URL?) async -> DeepLinkResolution? {
        guard let url, url.scheme?.lowercased() == "songpad" else {
            return nil
        }
        let host = url.host?.lowercased()
        let pathComponents = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        let targetId = pathComponents.last
        return await resolve(host: host, id: targetId)
    }

    public func resolve(host: String?, id: String?) async -> DeepLinkResolution {
        switch host?.lowercased() {
        case "library":
            return .library

        case "import":
            return .stagedImport

        case "song":
            guard let id, !id.isEmpty,
                  let song = await songs.getSong(songId: id) else {
                return .library
            }
            return .route(.songDetail(songId: song.id, tab: .home, targetId: nil))

        case "take":
            guard let id, !id.isEmpty,
                  let take = await takes.getTake(takeId: id),
                  let songId = take.songId else {
                return .library
            }
            return .route(.songDetail(songId: songId, tab: .takes, targetId: take.id))

        default:
            return .library
        }
    }
}
