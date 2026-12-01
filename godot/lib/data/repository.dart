import 'dart:math';

import 'package:sqlite3/sqlite3.dart';

import 'database.dart';
import 'models.dart';

/// All reads and writes go through here. The UI never touches SQL.
class Repository {
  Repository(this._app);

  final AppDatabase _app;
  final Random _rnd = Random();

  Database get _db => _app.db;

  String _newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
      '${_rnd.nextInt(1 << 30).toRadixString(36)}';

  int _now() => DateTime.now().millisecondsSinceEpoch;

  int _txDepth = 0;

  /// Runs [action] in one transaction. Nested calls join the outer one, so a
  /// batch of saves commits once instead of once per note.
  T _tx<T>(T Function() action) {
    if (_txDepth > 0) return action();
    _txDepth++;
    _db.execute('BEGIN');
    try {
      final result = action();
      _db.execute('COMMIT');
      return result;
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    } finally {
      _txDepth--;
    }
  }

  /// Public wrapper: everything inside is committed together.
  T transaction<T>(T Function() action) => _tx(action);

  // ---------------------------------------------------------------- classes

  /// Creates the few broad root classes on first launch. Narrow classes
  /// (for example "GitHub projects") are created by the user later.
  void seedIfEmpty() {
    final count =
        _db.select('SELECT COUNT(*) AS c FROM classes').first['c'] as int;
    if (count > 0) return;
    _tx(() {
      _insertClass('События', const [], 0xFFFFD9A0, false);
      _insertClass('Доступы', const [], 0xFFA8E0C8, true);
      _insertClass('Знания', const [], 0xFF9BB7FF, false);
      _insertClass('Проекты', const [], 0xFFD0C4FF, false);
    });
  }

  String _insertClass(
    String name,
    List<String> parentIds,
    int color,
    bool encrypted,
  ) {
    final id = _newId();
    _db.execute(
      'INSERT INTO classes(id, name, color, encrypted, created_at) '
      'VALUES (?, ?, ?, ?, ?)',
      [id, name, color, encrypted ? 1 : 0, _now()],
    );
    for (final parentId in parentIds) {
      _db.execute(
        'INSERT OR IGNORE INTO class_parents(class_id, parent_id) VALUES (?, ?)',
        [id, parentId],
      );
    }
    return id;
  }

  String createClass(
    String name,
    List<String> parentIds, {
    int color = 0xFF9BB7FF,
    bool encrypted = false,
  }) {
    return _tx(() => _insertClass(name.trim(), parentIds, color, encrypted));
  }

  List<NoteClass> classes() {
    final parents = <String, List<String>>{};
    for (final r in _db.select('SELECT class_id, parent_id FROM class_parents')) {
      (parents[r['class_id'] as String] ??= []).add(r['parent_id'] as String);
    }
    return [
      for (final r in _db.select('SELECT * FROM classes ORDER BY name COLLATE NOCASE'))
        NoteClass(
          id: r['id'] as String,
          name: r['name'] as String,
          color: r['color'] as int,
          encrypted: (r['encrypted'] as int) == 1,
          parentIds: parents[r['id'] as String] ?? const [],
        ),
    ];
  }

  /// The class itself and everything below it.
  Set<String> descendantIds(String classId) {
    final rows = _db.select(
      'WITH RECURSIVE d(id) AS ('
      '  SELECT ? '
      '  UNION '
      '  SELECT cp.class_id FROM class_parents cp JOIN d ON cp.parent_id = d.id'
      ') SELECT id FROM d',
      [classId],
    );
    return {for (final r in rows) r['id'] as String};
  }

  /// Adds one more parent to a class. Cycles are rejected.
  void addParent(String classId, String parentId) {
    if (classId == parentId || descendantIds(classId).contains(parentId)) {
      throw ArgumentError('A class cannot become a child of its own descendant.');
    }
    _db.execute(
      'INSERT OR IGNORE INTO class_parents(class_id, parent_id) VALUES (?, ?)',
      [classId, parentId],
    );
  }

  /// Behavior is inherited: if any class of the note, or any ancestor of
  /// those classes, requires encryption, the note is encrypted.
  /// The stricter rule always wins.
  bool isNoteEncrypted(String noteId) {
    final rows = _db.select(
      'WITH RECURSIVE a(id) AS ('
      '  SELECT class_id FROM note_classes WHERE note_id = ? '
      '  UNION '
      '  SELECT cp.parent_id FROM class_parents cp JOIN a ON cp.class_id = a.id'
      ') SELECT 1 FROM classes c JOIN a ON c.id = a.id WHERE c.encrypted = 1 LIMIT 1',
      [noteId],
    );
    return rows.isNotEmpty;
  }

  // ------------------------------------------------------------------ notes

  /// Creates or updates a note and its class links, and refreshes the
  /// search index. Returns the note id.
  String saveNote({
    String? id,
    required String title,
    required String body,
    required String primaryClassId,
    List<String> extraClassIds = const [],
    DateTime? eventAt,
  }) {
    final noteId = id ?? _newId();
    final now = _now();
    _tx(() {
      _db.execute(
        'INSERT INTO notes(id, title, body, event_at, created_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?) '
        'ON CONFLICT(id) DO UPDATE SET '
        '  title = excluded.title, body = excluded.body, '
        '  event_at = excluded.event_at, updated_at = excluded.updated_at',
        [noteId, title, body, eventAt?.millisecondsSinceEpoch, now, now],
      );

      _db.execute('DELETE FROM note_classes WHERE note_id = ?', [noteId]);
      _db.execute(
        'INSERT INTO note_classes(note_id, class_id, is_primary) VALUES (?, ?, 1)',
        [noteId, primaryClassId],
      );
      for (final classId in extraClassIds.toSet()) {
        if (classId == primaryClassId) continue;
        _db.execute(
          'INSERT INTO note_classes(note_id, class_id, is_primary) VALUES (?, ?, 0)',
          [noteId, classId],
        );
      }

      _db.execute('DELETE FROM notes_fts WHERE note_id = ?', [noteId]);
      _db.execute(
        'INSERT INTO notes_fts(note_id, title, body) VALUES (?, ?, ?)',
        [noteId, title, body],
      );
    });
    return noteId;
  }

  void deleteNote(String id) {
    _tx(() {
      _db.execute('DELETE FROM notes_fts WHERE note_id = ?', [id]);
      _db.execute('DELETE FROM notes WHERE id = ?', [id]);
    });
  }

  /// All notes with two queries in total (not one per note), so it stays fast
  /// with thousands of notes.
  List<Note> allNotes() {
    final links = <String, List<Row>>{};
    for (final l in _db.select('SELECT note_id, class_id, is_primary FROM note_classes')) {
      (links[l['note_id'] as String] ??= []).add(l);
    }
    return [
      for (final r in _db.select('SELECT * FROM notes ORDER BY updated_at DESC'))
        _noteFromRow(r, links[r['id'] as String] ?? const []),
    ];
  }

  /// Notes of a class including all notes of its subclasses.
  List<Note> notesInClass(String classId) {
    final rows = _db.select(
      'WITH RECURSIVE d(id) AS ('
      '  SELECT ? '
      '  UNION '
      '  SELECT cp.class_id FROM class_parents cp JOIN d ON cp.parent_id = d.id'
      ') SELECT DISTINCT n.* FROM notes n '
      '  JOIN note_classes nc ON nc.note_id = n.id '
      '  JOIN d ON d.id = nc.class_id '
      'ORDER BY n.updated_at DESC',
      [classId],
    );
    return rows.map((r) => _noteFromRow(r)).toList();
  }

  // ----------------------------------------------------------------- search

  /// Keyword search that tolerates word endings (prefix match) and Polish
  /// diacritics. Semantic search ("how do I get into the building" finds
  /// "intercom code") is the next layer on top of this.
  List<Note> search(String query) {
    final tokens = query
        .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return allNotes();

    final prefixed = tokens.map((t) => '"$t"*').toList();
    var rows = _ftsQuery(prefixed.join(' '));
    if (rows.isEmpty && tokens.length > 1) {
      rows = _ftsQuery(prefixed.join(' OR '));
    }
    return rows.map((r) => _noteFromRow(r)).toList();
  }

  ResultSet _ftsQuery(String match) => _db.select(
        'SELECT n.* FROM notes_fts JOIN notes n ON n.id = notes_fts.note_id '
        'WHERE notes_fts MATCH ? ORDER BY bm25(notes_fts)',
        [match],
      );

  // ---------------------------------------------------------------- helpers

  Note _noteFromRow(Row r, [List<Row>? preloaded]) {
    final id = r['id'] as String;
    final links = preloaded ??
        _db.select(
          'SELECT class_id, is_primary FROM note_classes WHERE note_id = ?',
          [id],
        );
    String? primary;
    final classIds = <String>[];
    for (final l in links) {
      final classId = l['class_id'] as String;
      classIds.add(classId);
      if ((l['is_primary'] as int) == 1) primary = classId;
    }
    final eventAt = r['event_at'] as int?;
    return Note(
      id: id,
      title: r['title'] as String,
      body: r['body'] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(r['updated_at'] as int),
      eventAt:
          eventAt == null ? null : DateTime.fromMillisecondsSinceEpoch(eventAt),
      primaryClassId: primary,
      classIds: classIds,
    );
  }
}
