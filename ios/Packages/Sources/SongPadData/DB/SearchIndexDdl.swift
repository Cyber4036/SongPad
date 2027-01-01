import Foundation

/// FTS5 `search_index` virtual table, its 12 maintenance triggers, rebuild statements, and search query.
public enum SearchIndexDdl: Sendable {
    public static let table = "search_index"

    public static let typeSong = "song"
    public static let typeSection = "section"
    public static let typeNote = "note"
    public static let typeTake = "take"

    public static let createTable = """
        CREATE VIRTUAL TABLE IF NOT EXISTS \(table) USING fts5(
            search_title,
            search_content,
            entity_id      UNINDEXED,
            song_id        UNINDEXED,
            entity_type    UNINDEXED,
            tokenize = "unicode61 remove_diacritics 2",
            prefix = '2 3 4'
        )
        """

    private static let sectionLabel = """
        CASE new.tag
            WHEN 'CUSTOM' THEN COALESCE(NULLIF(new.custom_label, ''), 'Custom')
            ELSE (CASE new.tag
                    WHEN 'INTRO' THEN 'Intro' WHEN 'VERSE' THEN 'Verse' WHEN 'PRE_CHORUS' THEN 'Pre-Chorus'
                    WHEN 'CHORUS' THEN 'Chorus' WHEN 'POST_CHORUS' THEN 'Post-Chorus' WHEN 'BRIDGE' THEN 'Bridge'
                    WHEN 'OUTRO' THEN 'Outro' ELSE new.tag END)
                 || COALESCE(' ' || new.number, '')
        END
        """

    private static let sectionSong = "(SELECT song_id FROM lyrics_document WHERE id = new.document_id)"

    private static func deleteByEntity(_ idExpr: String) -> String {
        "DELETE FROM \(table) WHERE entity_id = \(idExpr)"
    }

    public static let triggers: [String] = [
        // ── song ──
        """
        CREATE TRIGGER IF NOT EXISTS song_ai AFTER INSERT ON song WHEN new.deleted = 0 BEGIN
            INSERT INTO \(table)(search_title, search_content, entity_id, song_id, entity_type)
            VALUES (new.name, '', new.id, new.id, '\(typeSong)');
        END
        """,
        """
        CREATE TRIGGER IF NOT EXISTS song_au AFTER UPDATE ON song BEGIN
            \(deleteByEntity("old.id"));
            INSERT INTO \(table)(search_title, search_content, entity_id, song_id, entity_type)
            SELECT new.name, '', new.id, new.id, '\(typeSong)' WHERE new.deleted = 0;
        END
        """,
        """
        CREATE TRIGGER IF NOT EXISTS song_ad AFTER DELETE ON song BEGIN
            \(deleteByEntity("old.id"));
        END
        """,
        // ── section ──
        """
        CREATE TRIGGER IF NOT EXISTS section_ai AFTER INSERT ON section WHEN new.deleted = 0 BEGIN
            INSERT INTO \(table)(search_title, search_content, entity_id, song_id, entity_type)
            VALUES (\(sectionLabel), new.body_text, new.id, \(sectionSong), '\(typeSection)');
        END
        """,
        """
        CREATE TRIGGER IF NOT EXISTS section_au AFTER UPDATE ON section BEGIN
            \(deleteByEntity("old.id"));
            INSERT INTO \(table)(search_title, search_content, entity_id, song_id, entity_type)
            SELECT \(sectionLabel), new.body_text, new.id, \(sectionSong), '\(typeSection)' WHERE new.deleted = 0;
        END
        """,
        """
        CREATE TRIGGER IF NOT EXISTS section_ad AFTER DELETE ON section BEGIN
            \(deleteByEntity("old.id"));
        END
        """,
        // ── note ──
        """
        CREATE TRIGGER IF NOT EXISTS note_ai AFTER INSERT ON note WHEN new.deleted = 0 BEGIN
            INSERT INTO \(table)(search_title, search_content, entity_id, song_id, entity_type)
            VALUES ('', new.body_text, new.id, new.song_id, '\(typeNote)');
        END
        """,
        """
        CREATE TRIGGER IF NOT EXISTS note_au AFTER UPDATE ON note BEGIN
            \(deleteByEntity("old.id"));
            INSERT INTO \(table)(search_title, search_content, entity_id, song_id, entity_type)
            SELECT '', new.body_text, new.id, new.song_id, '\(typeNote)' WHERE new.deleted = 0;
        END
        """,
        """
        CREATE TRIGGER IF NOT EXISTS note_ad AFTER DELETE ON note BEGIN
            \(deleteByEntity("old.id"));
        END
        """,
        // ── take ──
        """
        CREATE TRIGGER IF NOT EXISTS take_ai AFTER INSERT ON take WHEN new.deleted = 0 BEGIN
            INSERT INTO \(table)(search_title, search_content, entity_id, song_id, entity_type)
            VALUES (new.name, '', new.id, new.song_id, '\(typeTake)');
        END
        """,
        """
        CREATE TRIGGER IF NOT EXISTS take_au AFTER UPDATE ON take BEGIN
            \(deleteByEntity("old.id"));
            INSERT INTO \(table)(search_title, search_content, entity_id, song_id, entity_type)
            SELECT new.name, '', new.id, new.song_id, '\(typeTake)' WHERE new.deleted = 0;
        END
        """,
        """
        CREATE TRIGGER IF NOT EXISTS take_ad AFTER DELETE ON take BEGIN
            \(deleteByEntity("old.id"));
        END
        """,
    ]

    public static let allStatements: [String] = [createTable] + triggers

    public static let rebuild: [String] = [
        "DELETE FROM \(table)",
        "INSERT INTO \(table)(search_title, search_content, entity_id, song_id, entity_type) SELECT name, '', id, id, '\(typeSong)' FROM song WHERE deleted = 0",
        "INSERT INTO \(table)(search_title, search_content, entity_id, song_id, entity_type) SELECT name, '', id, song_id, '\(typeTake)' FROM take WHERE deleted = 0",
        "INSERT INTO \(table)(search_title, search_content, entity_id, song_id, entity_type) SELECT '', body_text, id, song_id, '\(typeNote)' FROM note WHERE deleted = 0",
        """
        INSERT INTO \(table)(search_title, search_content, entity_id, song_id, entity_type)
        SELECT \(sectionLabel.replacingOccurrences(of: "new.", with: "s.")), s.body_text, s.id, d.song_id, '\(typeSection)'
        FROM section s JOIN lyrics_document d ON d.id = s.document_id WHERE s.deleted = 0
        """,
    ]

    public static let searchSql = """
        SELECT entity_id, song_id, entity_type, search_title,
               snippet(\(table), -1, '<b>', '</b>', '…', 24) AS snippet_text,
               bm25(\(table), 4.0, 1.0) AS rank
        FROM \(table)
        WHERE \(table) MATCH ? AND (? IS NULL OR song_id = ?)
        ORDER BY rank
        LIMIT 50
        """
}
