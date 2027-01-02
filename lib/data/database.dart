import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

/// Owns the SQLite connection and the schema.
///
/// Notes live in the database now. Later they can be mirrored to Markdown
/// files on disk, the database then becomes an index.
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;

  /// Set when a migration changed what goes into the search index; the
  /// repository rebuilds the index once on start.
  bool needsReindex = false;

  /// Where the file is, or null for an in-memory database.
  String? path;

  /// Opens (and migrates) a database file. Pure Dart: the app and the
  /// command line tool for AI clients (`bin/nexus_mcp.dart`) both use it.
  static AppDatabase openFile(String path) {
    return AppDatabase._init(sqlite3.open(path), path);
  }

  static AppDatabase openInMemory() =>
      AppDatabase._init(sqlite3.openInMemory());

  static AppDatabase _init(Database db, [String? path]) {
    final app = AppDatabase._(db);
    app.path = path;
    app._migrate();
    return app;
  }

  /// The newest schema version this code knows.
  static const latestVersion = 7;

  /// Writes a consistent copy of the database to [file] (replacing it).
  void backupTo(String file) {
    final f = File(file);
    if (f.existsSync()) f.deleteSync();
    db.execute('VACUUM INTO ?', [file]);
  }

  /// A dated copy next to the database (`nexus.db.before-import-2026....bak`);
  /// only the newest [keep] copies with the same [label] are kept. Returns the
  /// path, or null for an in-memory database.
  String? snapshot(String label, {int keep = 3}) {
    final base = path;
    if (base == null) return null;
    final stamp = DateTime.now().toIso8601String().replaceAll(
      RegExp(r'[:.]'),
      '-',
    );
    final target = '$base.$label-$stamp.bak';
    backupTo(target);
    final sep = Platform.pathSeparator;
    final dir = File(base).parent;
    final name = base.split(sep).last;
    final old = dir.listSync().whereType<File>().where((f) {
      final n = f.path.split(sep).last;
      return n.startsWith('$name.$label-') && n.endsWith('.bak');
    }).toList()..sort((a, b) => b.path.compareTo(a.path));
    for (final f in old.skip(keep)) {
      f.deleteSync();
    }
    return target;
  }

  void _migrate() {
    db.execute('PRAGMA foreign_keys = ON');
    // The app and an AI tool may use the file at the same time: wait for a
    // lock instead of failing, and let readers work while someone writes.
    db.execute('PRAGMA busy_timeout = 5000');
    db.execute('PRAGMA journal_mode = WAL');
    db.execute(
      'PRAGMA synchronous = NORMAL',
    ); // safe with WAL, much faster writes
    final version =
        db.select('PRAGMA user_version').first['user_version'] as int;
    // Before a migration of an existing database keep a copy to go back to.
    if (version > 0 && version < latestVersion && path != null) {
      backupTo('$path.before-v$latestVersion.bak');
    }

    if (version < 1) {
      for (final sql in _schemaV1) {
        db.execute(sql);
      }
      db.execute('PRAGMA user_version = 1');
    }
    if (version < 2) {
      for (final sql in _schemaV2) {
        db.execute(sql);
      }
      db.execute('PRAGMA user_version = 2');
      needsReindex = true;
    }
    if (version < 3) {
      for (final sql in _schemaV3) {
        db.execute(sql);
      }
      db.execute('PRAGMA user_version = 3');
    }
    if (version < 4) {
      for (final sql in _schemaV4) {
        db.execute(sql);
      }
      db.execute('PRAGMA user_version = 4');
    }
    if (version < 5) {
      for (final sql in _schemaV5) {
        db.execute(sql);
      }
      db.execute('PRAGMA user_version = 5');
    }
    if (version < 6) {
      for (final sql in _schemaV6) {
        db.execute(sql);
      }
      db.execute(
        "INSERT INTO app_state(key, value) "
        "SELECT 'classes_seeded', '1' WHERE EXISTS (SELECT 1 FROM classes)",
      );
      db.execute('PRAGMA user_version = 6');
    }
    if (version < 7) {
      for (final sql in _schemaV7) {
        db.execute(sql);
      }
      db.execute('PRAGMA user_version = 7');
    }
  }

  void close() => db.dispose();
}

const _schemaV1 = <String>[
  // A class is a node of the class graph. It can have several parents.
  '''
  CREATE TABLE classes (
    id         TEXT PRIMARY KEY,
    name       TEXT NOT NULL,
    color      INTEGER NOT NULL DEFAULT 4288395263,
    encrypted  INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL
  )
  ''',
  '''
  CREATE TABLE class_parents (
    class_id  TEXT NOT NULL REFERENCES classes(id) ON DELETE CASCADE,
    parent_id TEXT NOT NULL REFERENCES classes(id) ON DELETE CASCADE,
    PRIMARY KEY (class_id, parent_id)
  )
  ''',
  '''
  CREATE TABLE notes (
    id         TEXT PRIMARY KEY,
    title      TEXT NOT NULL,
    body       TEXT NOT NULL DEFAULT '',
    event_at   INTEGER,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
  )
  ''',
  // A note has one primary class and any number of additional ones.
  '''
  CREATE TABLE note_classes (
    note_id    TEXT NOT NULL REFERENCES notes(id) ON DELETE CASCADE,
    class_id   TEXT NOT NULL REFERENCES classes(id) ON DELETE CASCADE,
    is_primary INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (note_id, class_id)
  )
  ''',
  'CREATE INDEX idx_note_classes_class ON note_classes(class_id)',
  // Reminders are stored now; scheduling them in the OS comes next.
  '''
  CREATE TABLE reminders (
    id          TEXT PRIMARY KEY,
    note_id     TEXT NOT NULL REFERENCES notes(id) ON DELETE CASCADE,
    fire_at     INTEGER NOT NULL,
    repeat_rule TEXT
  )
  ''',
  // Full-text index. unicode61 with remove_diacritics handles Polish letters.
  '''
  CREATE VIRTUAL TABLE notes_fts USING fts5(
    note_id UNINDEXED,
    title,
    body,
    tokenize = 'unicode61 remove_diacritics 2'
  )
  ''',
];

/// v2: reminders on notes (repeat rule, lead times, class defaults), search
/// aliases, and a search index with stemmed text of title, body, aliases and
/// class names.
const _schemaV2 = <String>[
  "ALTER TABLE notes ADD COLUMN repeat_rule TEXT NOT NULL DEFAULT 'none'",
  'ALTER TABLE notes ADD COLUMN lead_minutes TEXT',
  "ALTER TABLE notes ADD COLUMN keywords TEXT NOT NULL DEFAULT ''",
  'ALTER TABLE classes ADD COLUMN lead_minutes TEXT',
  'DROP TABLE IF EXISTS notes_fts',
  '''
  CREATE VIRTUAL TABLE notes_fts USING fts5(
    note_id UNINDEXED,
    title,
    body,
    keywords,
    classes,
    tokenize = 'unicode61 remove_diacritics 2'
  )
  ''',
];

/// v3: note types, statuses and completion history, links between notes,
/// an archive flag, a default type per class, indexes for the common queries.
const _schemaV3 = <String>[
  "ALTER TABLE notes ADD COLUMN kind TEXT NOT NULL DEFAULT 'note'",
  "ALTER TABLE notes ADD COLUMN status TEXT NOT NULL DEFAULT 'open'",
  'ALTER TABLE notes ADD COLUMN done_at INTEGER',
  "ALTER TABLE notes ADD COLUMN fields TEXT NOT NULL DEFAULT '{}'",
  'ALTER TABLE notes ADD COLUMN archived INTEGER NOT NULL DEFAULT 0',
  'ALTER TABLE classes ADD COLUMN default_kind TEXT',
  '''
  CREATE TABLE note_links (
    from_id TEXT NOT NULL REFERENCES notes(id) ON DELETE CASCADE,
    to_id   TEXT NOT NULL REFERENCES notes(id) ON DELETE CASCADE,
    kind    TEXT NOT NULL DEFAULT 'ref',
    PRIMARY KEY (from_id, to_id, kind)
  )
  ''',
  'CREATE INDEX idx_note_links_to ON note_links(to_id)',
  '''
  CREATE TABLE completions (
    id      INTEGER PRIMARY KEY AUTOINCREMENT,
    note_id TEXT NOT NULL REFERENCES notes(id) ON DELETE CASCADE,
    at      INTEGER NOT NULL
  )
  ''',
  'CREATE INDEX idx_completions_note ON completions(note_id)',
  'CREATE INDEX idx_notes_updated ON notes(updated_at)',
  'CREATE INDEX idx_notes_event ON notes(event_at)',
  'CREATE INDEX idx_notes_kind ON notes(kind, archived)',
];

/// v4: what an external AI did (a log with the state before, so it can be
/// rolled back) and the changes it only proposed (the user accepts or rejects).
const _schemaV4 = <String>[
  '''
  CREATE TABLE ai_log (
    id      INTEGER PRIMARY KEY AUTOINCREMENT,
    at      INTEGER NOT NULL,
    client  TEXT NOT NULL,
    tool    TEXT NOT NULL,
    summary TEXT NOT NULL,
    note_id TEXT,
    before  TEXT,
    undone  INTEGER NOT NULL DEFAULT 0
  )
  ''',
  '''
  CREATE TABLE ai_proposals (
    id      INTEGER PRIMARY KEY AUTOINCREMENT,
    at      INTEGER NOT NULL,
    client  TEXT NOT NULL,
    tool    TEXT NOT NULL,
    payload TEXT NOT NULL,
    summary TEXT NOT NULL,
    status  TEXT NOT NULL DEFAULT 'pending'
  )
  ''',
];

/// v5: private local search history and saved queries.
const _schemaV5 = <String>[
  '''
  CREATE TABLE search_records (
    query      TEXT PRIMARY KEY,
    is_saved   INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    last_used  INTEGER NOT NULL,
    use_count  INTEGER NOT NULL DEFAULT 1
  )
  ''',
  'CREATE INDEX idx_search_records_saved_used ON search_records(is_saved, last_used DESC)',
];

/// v6: persistent state for intentionally empty class collections.
const _schemaV6 = <String>[
  '''
  CREATE TABLE app_state (
    key   TEXT PRIMARY KEY,
    value TEXT NOT NULL
  )
  ''',
];

/// v7: locally cached vectors for opt-in semantic search.
const _schemaV7 = <String>[
  '''
  CREATE TABLE note_embeddings (
    note_id TEXT PRIMARY KEY REFERENCES notes(id) ON DELETE CASCADE,
    model_id TEXT NOT NULL,
    note_updated_at INTEGER NOT NULL,
    vector BLOB NOT NULL
  )
  ''',
];
