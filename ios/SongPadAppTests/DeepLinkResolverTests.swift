import FeatureSong
import Foundation
import SongPadDataTesting
import SongPadModel
@testable import SongPadApp
import XCTest

final class DeepLinkResolverTests: XCTestCase {
    private var memory: InMemoryStore!
    private var songs: FakeSongRepository!
    private var takes: FakeTakeRepository!
    private var resolver: DeepLinkResolver!

    override func setUp() {
        super.setUp()
        memory = InMemoryStore()
        songs = FakeSongRepository(store: memory)
        takes = FakeTakeRepository(store: memory)
        resolver = DeepLinkResolver(songs: songs, takes: takes)
    }

    func testSongDeepLinkResolvesWhenSongExists() async throws {
        let created = try await songs.create(name: "Midnight Chords").get()
        let url = try XCTUnwrap(URL(string: "songpad://song/\(created.id)"))

        let resolution = await resolver.resolve(url: url)

        XCTAssertEqual(
            resolution,
            .route(.songDetail(songId: created.id, tab: .home, targetId: nil))
        )
    }

    func testSongDeepLinkFallsBackToLibraryWhenDeletedOrMissing() async throws {
        let created = try await songs.create(name: "Temporary Song").get()
        _ = await songs.softDelete(songId: created.id)

        let deletedURL = try XCTUnwrap(URL(string: "songpad://song/\(created.id)"))
        let missingURL = try XCTUnwrap(URL(string: "songpad://song/nonexistent-id"))

        let deletedRes = await resolver.resolve(url: deletedURL)
        let missingRes = await resolver.resolve(url: missingURL)

        XCTAssertEqual(deletedRes, .library)
        XCTAssertEqual(missingRes, .library)
    }

    func testTakeDeepLinkResolvesToTakesTabWhenAssignedToSong() async throws {
        let song = try await songs.create(name: "Ocean Verse").get()
        let take = Take(
            id: "take-assigned-1",
            songId: song.id,
            name: "Voice take 1",
            type: .voice,
            status: .ready,
            durationMs: 4_500,
            audio: nil,
            midi: nil,
            meta: .create(now: memory.clock.nowMillis())
        )
        memory.takes.update { current in
            var copy = current
            copy[take.id] = take
            return copy
        }

        let url = try XCTUnwrap(URL(string: "songpad://take/\(take.id)"))
        let resolution = await resolver.resolve(url: url)

        XCTAssertEqual(
            resolution,
            .route(.songDetail(songId: song.id, tab: .takes, targetId: take.id))
        )
    }

    func testTakeDeepLinkFallsBackToLibraryWhenDeleted() async throws {
        let song = try await songs.create(name: "Deleted Take Song").get()
        let take = Take(
            id: "take-deleted-1",
            songId: song.id,
            name: "Deleted Take",
            type: .voice,
            status: .ready,
            durationMs: 3_000,
            audio: nil,
            midi: nil,
            meta: .create(now: memory.clock.nowMillis())
        )
        memory.takes.update { current in
            var copy = current
            copy[take.id] = take
            return copy
        }
        _ = await takes.softDelete(takeId: take.id)

        let url = try XCTUnwrap(URL(string: "songpad://take/\(take.id)"))
        let resolution = await resolver.resolve(url: url)

        XCTAssertEqual(resolution, .library)
    }

    func testTakeDeepLinkFallsBackToLibraryWhenUnfiled() async throws {
        let unfiledTake = Take(
            id: "take-unfiled-1",
            songId: nil,
            name: "Unfiled Take",
            type: .piano,
            status: .ready,
            durationMs: 2_500,
            audio: nil,
            midi: nil,
            meta: .create(now: memory.clock.nowMillis())
        )
        memory.takes.update { current in
            var copy = current
            copy[unfiledTake.id] = unfiledTake
            return copy
        }

        let url = try XCTUnwrap(URL(string: "songpad://take/\(unfiledTake.id)"))
        let resolution = await resolver.resolve(url: url)

        XCTAssertEqual(resolution, .library)
    }

    func testLibraryAndImportAndInvalidSchemeDeepLinks() async throws {
        let libraryURL = try XCTUnwrap(URL(string: "songpad://library"))
        let importURL = try XCTUnwrap(URL(string: "songpad://import"))
        let unknownHostURL = try XCTUnwrap(URL(string: "songpad://unknown/123"))
        let otherSchemeURL = try XCTUnwrap(URL(string: "https://songpad.app/song/123"))

        let libraryRes = await resolver.resolve(url: libraryURL)
        let importRes = await resolver.resolve(url: importURL)
        let unknownRes = await resolver.resolve(url: unknownHostURL)
        let otherRes = await resolver.resolve(url: otherSchemeURL)
        let nilRes = await resolver.resolve(url: nil)

        XCTAssertEqual(libraryRes, .library)
        XCTAssertEqual(importRes, .stagedImport)
        XCTAssertEqual(unknownRes, .library)
        XCTAssertNil(otherRes)
        XCTAssertNil(nilRes)
    }
}
