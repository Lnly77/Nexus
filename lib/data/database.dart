import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

/// Owns the SQLite connection and the schema.
///
/// Notes live in the database now. Later they can be mirrored to Markdown
/// files on disk, the database then becomes an index.
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;

  static Future<AppDatabase> open() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, 'second_brain.db'));
    return AppDatabase._init(sqlite3.open(file.path));
  }

  static AppDatabase openInMemory() =>
      AppDatabase._init(sqlite3.openInMemory());

  static AppDatabase _init(Database db) {
    final app = AppDatabase._(db);
    app._migrate();
    return app;
  }

  void _migrate() {
    db.execute('PRAGMA foreign_keys = ON');
    final version = db.select('PRAGMA user_version').first['user_version'] as int;

    if (version < 1) {
      for (final sql in _schemaV1) {
        db.execute(sql);
      }
      db.execute('PRAGMA user_version = 1');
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
