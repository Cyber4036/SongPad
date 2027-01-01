import Foundation
import GRDB
import SongPadModel

public final class SearchEngineImpl: SearchEngine, @unchecked Sendable {
    private let db: SongPadDatabase

    public init(db: SongPadDatabase) {
        self.db = db
    }

    public func searchGlobal(query: String) -> AsyncStream<SearchResults> {
        run(query: query, songId: nil)
    }

    public func searchInSong(songId: String, query: String) -> AsyncStream<SearchResults> {
        run(query: query, songId: songId)
    }

    func searchOnce(query: String, songId: String? = nil) async -> SearchResults {
        guard let match = FtsQueryBuilder.build(query) else {
            return .empty
        }
        return (try? await db.dbWriter.read { database in
            try Self.fetchResults(match: match, songId: songId, in: database)
        }) ?? .empty
    }

    private func run(query: String, songId: String?) -> AsyncStream<SearchResults> {
        guard let match = FtsQueryBuilder.build(query) else {
            return AsyncStream { continuation in
                continuation.yield(.empty)
                continuation.finish()
            }
        }
        return db.observeValues { database in
            // Ensure GRDB's ValueObservation tracks all 4 indexed source tables alongside FTS5 search_index.
            _ = try String.fetchOne(database, sql: "SELECT id FROM song LIMIT 0")
            _ = try String.fetchOne(database, sql: "SELECT id FROM section LIMIT 0")
            _ = try String.fetchOne(database, sql: "SELECT id FROM note LIMIT 0")
            _ = try String.fetchOne(database, sql: "SELECT id FROM take LIMIT 0")
            return try Self.fetchResults(match: match, songId: songId, in: database)
        }
    }

    private static func fetchResults(
        match: String,
        songId: String?,
        in database: Database
    ) throws -> SearchResults {
        let rows = try SearchRow.fetchAll(
            database,
            sql: SearchIndexDdl.searchSql,
            arguments: [match, songId, songId]
        )

        var songs: [SongMatch] = []
        var lyrics: [SectionMatch] = []
        var notes: [NoteMatch] = []
        var takes: [TakeMatch] = []

        for row in rows {
            let trimmedSnippet = row.snippetText.trimmingCharacters(in: .whitespacesAndNewlines)
            switch row.entityType {
            case SearchIndexDdl.typeSong:
                songs.append(
                    SongMatch(
                        songId: row.entityId,
                        name: row.searchTitle,
                        snippet: trimmedSnippet.isEmpty ? row.searchTitle : row.snippetText,
                        rank: row.rank
                    )
                )
            case SearchIndexDdl.typeSection:
                let docId: String
                if row.songId == nil {
                    docId = (try String.fetchOne(
                        database,
                        sql: "SELECT document_id FROM section WHERE id = ?",
                        arguments: [row.entityId]
                    )) ?? ""
                } else {
                    docId = ""
                }
                lyrics.append(
                    SectionMatch(
                        sectionId: row.entityId,
                        songId: row.songId ?? "",
                        label: row.searchTitle,
                        snippet: row.snippetText,
                        rank: row.rank,
                        documentId: docId
                    )
                )
            case SearchIndexDdl.typeNote:
                notes.append(
                    NoteMatch(
                        noteId: row.entityId,
                        songId: row.songId ?? "",
                        snippet: row.snippetText,
                        rank: row.rank
                    )
                )
            case SearchIndexDdl.typeTake:
                takes.append(
                    TakeMatch(
                        takeId: row.entityId,
                        songId: row.songId,
                        name: row.searchTitle,
                        snippet: trimmedSnippet.isEmpty ? row.searchTitle : row.snippetText,
                        rank: row.rank
                    )
                )
            default:
                break
            }
        }

        return SearchResults(songs: songs, lyrics: lyrics, notes: notes, takes: takes)
    }
}
