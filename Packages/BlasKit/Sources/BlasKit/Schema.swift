import Foundation

/// The database's shape. A migration is never edited once it has shipped: a change is a new one at the end.
enum Schema {
    static let migrations: [String] = [
        """
        CREATE TABLE pages(
            id INTEGER PRIMARY KEY,
            key TEXT NOT NULL UNIQUE,
            address TEXT NOT NULL,
            host TEXT NOT NULL,
            kind TEXT NOT NULL,
            title TEXT NOT NULL DEFAULT '',
            about TEXT NOT NULL DEFAULT '',
            summary TEXT NOT NULL DEFAULT '',
            author TEXT NOT NULL DEFAULT '',
            tags TEXT NOT NULL DEFAULT '',
            image TEXT NOT NULL DEFAULT '',
            language TEXT NOT NULL DEFAULT '',
            published REAL,
            first_seen REAL NOT NULL,
            last_seen REAL NOT NULL,
            visits INTEGER NOT NULL DEFAULT 0,
            seconds REAL NOT NULL DEFAULT 0,
            depth REAL NOT NULL DEFAULT 0,
            words INTEGER NOT NULL DEFAULT 0,
            text_hash TEXT NOT NULL DEFAULT '',
            space TEXT NOT NULL DEFAULT '',
            folder TEXT NOT NULL DEFAULT '',
            source TEXT NOT NULL DEFAULT 'browsed',
            starred INTEGER NOT NULL DEFAULT 0,
            read_at REAL,
            linked INTEGER NOT NULL DEFAULT 0,
            embedded INTEGER NOT NULL DEFAULT 0,
            digested INTEGER NOT NULL DEFAULT 0
        );
        CREATE INDEX pages_host ON pages(host);
        CREATE INDEX pages_last_seen ON pages(last_seen);
        CREATE INDEX pages_linked ON pages(linked) WHERE linked = 0;
        CREATE INDEX pages_embedded ON pages(embedded) WHERE embedded = 0;

        CREATE TABLE visits(
            id INTEGER PRIMARY KEY,
            page INTEGER NOT NULL REFERENCES pages(id) ON DELETE CASCADE,
            address TEXT NOT NULL,
            at REAL NOT NULL,
            seconds REAL NOT NULL DEFAULT 0,
            depth REAL NOT NULL DEFAULT 0,
            arrival TEXT NOT NULL,
            from_visit INTEGER,
            tab TEXT NOT NULL DEFAULT '',
            space TEXT NOT NULL DEFAULT '',
            profile TEXT NOT NULL DEFAULT ''
        );
        CREATE INDEX visits_at ON visits(at);
        CREATE INDEX visits_page ON visits(page, at);
        CREATE INDEX visits_from ON visits(from_visit) WHERE from_visit IS NOT NULL;

        CREATE TABLE documents(
            page INTEGER PRIMARY KEY REFERENCES pages(id) ON DELETE CASCADE,
            title TEXT NOT NULL DEFAULT '',
            address TEXT NOT NULL DEFAULT '',
            about TEXT NOT NULL DEFAULT '',
            body TEXT NOT NULL DEFAULT '',
            notes TEXT NOT NULL DEFAULT ''
        );
        CREATE VIRTUAL TABLE page_words USING fts5(title, address, about, body, notes,
            content='documents', content_rowid='page', tokenize='porter unicode61 remove_diacritics 2');
        CREATE TRIGGER documents_added AFTER INSERT ON documents BEGIN
            INSERT INTO page_words(rowid, title, address, about, body, notes) VALUES (new.page, new.title, new.address, new.about, new.body, new.notes);
        END;
        CREATE TRIGGER documents_removed AFTER DELETE ON documents BEGIN
            INSERT INTO page_words(page_words, rowid, title, address, about, body, notes) VALUES ('delete', old.page, old.title, old.address, old.about, old.body, old.notes);
        END;
        CREATE TRIGGER documents_changed AFTER UPDATE ON documents BEGIN
            INSERT INTO page_words(page_words, rowid, title, address, about, body, notes) VALUES ('delete', old.page, old.title, old.address, old.about, old.body, old.notes);
            INSERT INTO page_words(rowid, title, address, about, body, notes) VALUES (new.page, new.title, new.address, new.about, new.body, new.notes);
        END;

        CREATE TABLE versions(
            id INTEGER PRIMARY KEY,
            page INTEGER NOT NULL REFERENCES pages(id) ON DELETE CASCADE,
            at REAL NOT NULL,
            words INTEGER NOT NULL,
            body BLOB NOT NULL
        );
        CREATE INDEX versions_page ON versions(page, at);

        CREATE TABLE passages(
            id INTEGER PRIMARY KEY,
            page INTEGER NOT NULL REFERENCES pages(id) ON DELETE CASCADE,
            place INTEGER NOT NULL,
            text TEXT NOT NULL,
            vector BLOB
        );
        CREATE INDEX passages_page ON passages(page, place);

        CREATE TABLE entities(
            id INTEGER PRIMARY KEY,
            kind TEXT NOT NULL,
            key TEXT NOT NULL,
            name TEXT NOT NULL,
            about TEXT NOT NULL DEFAULT '',
            hidden INTEGER NOT NULL DEFAULT 0,
            UNIQUE(kind, key)
        );
        CREATE INDEX entities_key ON entities(key);
        CREATE TABLE mentions(
            page INTEGER NOT NULL REFERENCES pages(id) ON DELETE CASCADE,
            entity INTEGER NOT NULL REFERENCES entities(id) ON DELETE CASCADE,
            weight REAL NOT NULL,
            how TEXT NOT NULL,
            PRIMARY KEY(page, entity)
        ) WITHOUT ROWID;
        CREATE INDEX mentions_entity ON mentions(entity, page);

        CREATE TABLE facts(
            id INTEGER PRIMARY KEY,
            page INTEGER NOT NULL REFERENCES pages(id) ON DELETE CASCADE,
            subject INTEGER NOT NULL REFERENCES entities(id) ON DELETE CASCADE,
            relation TEXT NOT NULL,
            object INTEGER NOT NULL REFERENCES entities(id) ON DELETE CASCADE,
            at REAL NOT NULL,
            UNIQUE(page, subject, relation, object)
        );
        CREATE INDEX facts_subject ON facts(subject);
        CREATE INDEX facts_object ON facts(object);

        CREATE TABLE links(
            page INTEGER NOT NULL REFERENCES pages(id) ON DELETE CASCADE,
            key TEXT NOT NULL,
            anchor TEXT NOT NULL DEFAULT '',
            PRIMARY KEY(page, key)
        ) WITHOUT ROWID;
        CREATE INDEX links_key ON links(key);

        CREATE TABLE searches(
            id INTEGER PRIMARY KEY,
            visit INTEGER,
            engine TEXT NOT NULL,
            query TEXT NOT NULL,
            at REAL NOT NULL,
            times INTEGER NOT NULL DEFAULT 1
        );
        CREATE INDEX searches_at ON searches(at);

        CREATE TABLE notes(
            id INTEGER PRIMARY KEY,
            page INTEGER REFERENCES pages(id) ON DELETE CASCADE,
            kind TEXT NOT NULL,
            text TEXT NOT NULL,
            at REAL NOT NULL
        );
        CREATE INDEX notes_page ON notes(page);

        CREATE TABLE journal(
            day TEXT PRIMARY KEY,
            text TEXT NOT NULL,
            writer TEXT NOT NULL,
            at REAL NOT NULL
        );

        CREATE TABLE talks(
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL DEFAULT '',
            at REAL NOT NULL,
            page_key TEXT NOT NULL DEFAULT ''
        );
        CREATE TABLE messages(
            id INTEGER PRIMARY KEY,
            talk TEXT NOT NULL REFERENCES talks(id) ON DELETE CASCADE,
            role TEXT NOT NULL,
            text TEXT NOT NULL,
            at REAL NOT NULL
        );
        CREATE INDEX messages_talk ON messages(talk, id);

        CREATE TABLE settings(name TEXT PRIMARY KEY, value TEXT NOT NULL) WITHOUT ROWID;
        """,
        // Asked every few seconds: which pages wait for a digest (BlasStore.waitingForDigest, whose words these are).
        // And the graph's names, counted without a look at each mention's row.
        """
        CREATE INDEX pages_undigested ON pages(last_seen) WHERE digested = 0 AND words > 80;
        DROP INDEX mentions_entity;
        CREATE INDEX mentions_entity ON mentions(entity, page, weight);
        """,
        // Where reading stopped on a long page, by the words that stood there. And the words before a highlight, which tell
        // it from the same words elsewhere on its page.
        """
        CREATE TABLE places(
            page INTEGER PRIMARY KEY REFERENCES pages(id) ON DELETE CASCADE,
            words TEXT NOT NULL,
            depth REAL NOT NULL,
            at REAL NOT NULL
        );
        ALTER TABLE notes ADD COLUMN lead TEXT NOT NULL DEFAULT '';
        """,
    ]

    static func migrate(_ db: SQLite) throws {
        try db.script("PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL; PRAGMA foreign_keys = ON; PRAGMA temp_store = MEMORY;")
        let version = try db.count("PRAGMA user_version")
        guard version <= migrations.count else { throw BlasError.newerDatabase(version) }
        for (number, sql) in migrations.enumerated().dropFirst(version) {
            try db.transaction {
                try db.script(sql)
                try db.script("PRAGMA user_version = \(number + 1)")
            }
        }
        // An index without statistics is passed over, or worse, chosen where it doesn't fit.
        if version > 0, version < migrations.count { try db.script("PRAGMA analysis_limit = 400; ANALYZE;") }
    }
}

public enum BlasError: Error, LocalizedError {
    case newerDatabase(Int)
    case notFound(String)

    public var errorDescription: String? {
        switch self {
        case .newerDatabase(let version): "The database was written by a newer version (\(version))."
        case .notFound(let what): "Nothing found for \(what)."
        }
    }
}
