import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

import '../domain/note_kinds.dart';
import '../domain/reminder_planner.dart';
import '../domain/search_query.dart';
import '../domain/reminder_rules.dart';
import '../domain/text_norm.dart';
import 'database.dart';
import 'models.dart';

/// All reads and writes go through here. The UI never touches SQL.
class Repository {
  Repository(this._app) {
    if (_app.needsReindex) {
      reindexAll();
      _app.needsReindex = false;
    }
  }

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
    final seeded = _db.select(
      "SELECT value FROM app_state WHERE key = 'classes_seeded'",
    );
    if (seeded.isNotEmpty) return;
    final count =
        _db.select('SELECT COUNT(*) AS c FROM classes').first['c'] as int;
    _tx(() {
      if (count == 0) {
        _insertClass('События', const [], 0xFFFFD9A0, false);
        _insertClass('Доступы', const [], 0xFFA8E0C8, true);
        _insertClass('Знания', const [], 0xFF9BB7FF, false);
        _insertClass('Проекты', const [], 0xFFD0C4FF, false);
      }
      _db.execute(
        "INSERT INTO app_state(key, value) VALUES ('classes_seeded', '1')",
      );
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
    for (final r in _db.select(
      'SELECT class_id, parent_id FROM class_parents',
    )) {
      (parents[r['class_id'] as String] ??= []).add(r['parent_id'] as String);
    }
    return [
      for (final r in _db.select(
        'SELECT * FROM classes ORDER BY name COLLATE NOCASE',
      ))
        NoteClass(
          id: r['id'] as String,
          name: r['name'] as String,
          color: r['color'] as int,
          encrypted: (r['encrypted'] as int) == 1,
          parentIds: parents[r['id'] as String] ?? const [],
          leadMinutes: _decodeLead(r['lead_minutes'] as String?),
          defaultKind: r['default_kind'] as String?,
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
      throw ArgumentError(
        'A class cannot become a child of its own descendant.',
      );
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
  /// search index. Returns the note id. For an existing note every value that
  /// is not passed (type, status, fields, archive flag) keeps what is stored.
  String saveNote({
    String? id,
    required String title,
    required String body,
    required String primaryClassId,
    List<String> extraClassIds = const [],
    DateTime? eventAt,
    String repeat = 'none',
    List<int>? leadMinutes,
    String keywords = '',
    DateTime? updatedAt,
    String? kind,
    String? status,
    Map<String, Object?>? fields,
    bool? archived,
    DateTime? doneAt,
  }) {
    final noteId = id ?? _newId();
    final now = updatedAt?.millisecondsSinceEpoch ?? _now();
    _tx(() {
      final prev = _db.select(
        'SELECT kind, status, done_at, fields, archived FROM notes WHERE id = ?',
        [noteId],
      ).firstOrNull;
      final st = status ?? (prev?['status'] as String?) ?? 'open';
      var doneMs = prev?['done_at'] as int?;
      if (status != null && status != prev?['status'])
        doneMs = st == 'done' ? now : null;
      if (doneAt != null) doneMs = doneAt.millisecondsSinceEpoch;
      _db.execute(
        'INSERT INTO notes(id, title, body, event_at, repeat_rule, lead_minutes, keywords, '
        '  kind, status, done_at, fields, archived, created_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) '
        'ON CONFLICT(id) DO UPDATE SET '
        '  title = excluded.title, body = excluded.body, event_at = excluded.event_at, '
        '  repeat_rule = excluded.repeat_rule, lead_minutes = excluded.lead_minutes, '
        '  keywords = excluded.keywords, kind = excluded.kind, status = excluded.status, '
        '  done_at = excluded.done_at, fields = excluded.fields, archived = excluded.archived, '
        '  updated_at = excluded.updated_at',
        [
          noteId,
          title,
          body,
          eventAt?.millisecondsSinceEpoch,
          repeat,
          _encodeLead(leadMinutes),
          keywords,
          kind ?? (prev?['kind'] as String?) ?? 'note',
          st,
          doneMs,
          fields != null
              ? jsonEncode(fields)
              : (prev?['fields'] as String?) ?? '{}',
          archived == null
              ? (prev?['archived'] as int?) ?? 0
              : (archived ? 1 : 0),
          now,
          now,
        ],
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
      _syncLinks(noteId, body);
      _reindex(noteId);
    });
    return noteId;
  }

  void deleteNote(String id) {
    _tx(() {
      _db.execute('DELETE FROM notes_fts WHERE note_id = ?', [id]);
      _db.execute('DELETE FROM notes WHERE id = ?', [id]);
    });
  }

  /// Permanently removes notes, classes, and their dependent records.
  void clearAllNotesAndClasses() {
    _tx(() {
      _db.execute('DELETE FROM notes_fts');
      _db.execute('DELETE FROM notes');
      _db.execute('DELETE FROM classes');
      _db.execute(
        "INSERT INTO app_state(key, value) VALUES ('classes_seeded', '1') "
        "ON CONFLICT(key) DO UPDATE SET value = '1'",
      );
    });
  }

  /// All notes with two queries in total (not one per note), so it stays fast
  /// with thousands of notes.
  List<Note> allNotes({bool includeArchived = false}) {
    final links = <String, List<Row>>{};
    for (final l in _db.select(
      'SELECT note_id, class_id, is_primary FROM note_classes',
    )) {
      (links[l['note_id'] as String] ??= []).add(l);
    }

    return [
      for (final r in _db.select(
        includeArchived
            ? 'SELECT * FROM notes ORDER BY updated_at DESC'
            : 'SELECT * FROM notes WHERE archived = 0 ORDER BY updated_at DESC',
      ))
        _noteFromRow(r, links[r['id'] as String] ?? const []),
    ];
  }

  /// Unarchived notes that are safe to send to the on-device embedding model.
  /// Protected notes stay out of derived semantic indexes as well.
  List<Note> unprotectedNotes() {
    final protected = {
      for (final row in _db.select(
        'WITH RECURSIVE secure_class(id) AS ('
        ' SELECT id FROM classes WHERE encrypted = 1'
        ' UNION'
        ' SELECT cp.class_id FROM class_parents cp'
        ' JOIN secure_class s ON cp.parent_id = s.id'
        ') SELECT DISTINCT nc.note_id FROM note_classes nc'
        ' JOIN secure_class s ON s.id = nc.class_id',
      ))
        row['note_id'] as String,
    };
    if (protected.isNotEmpty) deleteSemanticVectors(protected);
    return allNotes().where((note) => !protected.contains(note.id)).toList();
  }

  /// Saved vectors are local caches; model revisions invalidate old vectors.
  Map<String, (int, List<double>)> semanticVectors(String modelId) {
    final vectors = <String, (int, List<double>)>{};
    for (final row in _db.select(
      'SELECT note_id, note_updated_at, vector FROM note_embeddings '
      'WHERE model_id = ?',
      [modelId],
    )) {
      final bytes = row['vector'] as Uint8List;
      final data = ByteData.sublistView(bytes);
      vectors[row['note_id'] as String] = (
        row['note_updated_at'] as int,
        [
          for (var i = 0; i + 4 <= bytes.length; i += 4)
            data.getFloat32(i, Endian.little),
        ],
      );
    }
    return vectors;
  }

  void saveSemanticVector(
    String noteId,
    String modelId,
    DateTime updatedAt,
    List<double> vector,
  ) {
    final bytes = Float32List.fromList(vector).buffer.asUint8List();
    _db.execute(
      'INSERT INTO note_embeddings(note_id, model_id, note_updated_at, vector) '
      'VALUES (?, ?, ?, ?) ON CONFLICT(note_id) DO UPDATE SET '
      'model_id = excluded.model_id, note_updated_at = excluded.note_updated_at, '
      'vector = excluded.vector',
      [noteId, modelId, updatedAt.millisecondsSinceEpoch, bytes],
    );
  }

  void deleteSemanticVectors(Iterable<String> noteIds) {
    final ids = noteIds.toList(growable: false);
    for (var start = 0; start < ids.length; start += 500) {
      final chunk = ids.sublist(start, min(start + 500, ids.length));
      final marks = List.filled(chunk.length, '?').join(',');
      _db.execute(
        'DELETE FROM note_embeddings WHERE note_id IN ($marks)',
        chunk,
      );
    }
  }

  /// How many notes have each class as their main class (one query).
  Map<String, int> primaryCounts() => {
    for (final r in _db.select(
      'SELECT class_id, COUNT(*) AS c FROM note_classes WHERE is_primary = 1 GROUP BY class_id',
    ))
      r['class_id'] as String: r['c'] as int,
  };

  /// Notes that have a date and are not archived, soonest first (reminders,
  /// the "Soon" screen): no need to read the whole base for them.
  List<Note> datedNotes() => [
    for (final r in _db.select(
      'SELECT * FROM notes WHERE event_at IS NOT NULL AND archived = 0 ORDER BY event_at',
    ))
      _noteFromRow(r),
  ];

  /// The archive: finished notes, newest first.
  List<Note> archivedNotes() => [
    for (final r in _db.select(
      'SELECT * FROM notes WHERE archived = 1 ORDER BY COALESCE(done_at, updated_at) DESC',
    ))
      _noteFromRow(r),
  ];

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
  List<Note> search(String query, {bool includeArchived = false}) {
    final tokens = TextNorm.tokens(query);
    if (tokens.isEmpty) return allNotes(includeArchived: includeArchived);

    // 1. every word, as a prefix of an indexed (stemmed) word
    final prefixed = tokens.map((t) => '"$t"*').toList();
    var rows = _ftsQuery(prefixed.join(' '), includeArchived);
    // 2. any word
    if (rows.isEmpty && tokens.length > 1)
      rows = _ftsQuery(prefixed.join(' OR '), includeArchived);
    if (rows.isNotEmpty) {
      return _rankSearch(query, rows.map((r) => _noteFromRow(r)).toList());
    }
    // 3. typos: compare with all indexed words
    return _rankSearch(query, _fuzzySearch(tokens, includeArchived));
  }

  List<Note> _rankSearch(String query, List<Note> notes) {
    if (notes.length < 2) return notes;
    final tokens = TextNorm.tokens(query).toSet();
    if (tokens.isEmpty) return notes;
    final classNames = {
      for (final c in classes()) c.id: TextNorm.tokens(c.name).toSet(),
    };
    final originalOrder = {
      for (var i = 0; i < notes.length; i++) notes[i].id: i,
    };

    double coverage(Iterable<String> words) {
      final terms = words.toSet();
      if (terms.isEmpty) return 0;
      return tokens
              .where(
                (token) => terms.any(
                  (term) => term.startsWith(token) || token.startsWith(term),
                ),
              )
              .length /
          tokens.length;
    }

    double score(Note note) {
      final title = TextNorm.tokens(note.title);
      final keywords = TextNorm.tokens(note.keywords);
      final body = TextNorm.tokens(note.body);
      final classesForNote = note.classIds.expand(
        (id) => classNames[id] ?? const <String>{},
      );
      final type = TextNorm.tokens(NoteKinds.byId(note.kind).name);
      final phrase = TextNorm.normalize(query);
      var value =
          coverage(title) * 8 +
          coverage(keywords) * 5 +
          coverage(classesForNote) * 3 +
          coverage(type) * 1.5 +
          coverage(body) * 2;
      if (TextNorm.normalize(note.title).contains(phrase)) value += 3;
      final ageDays = DateTime.now().difference(note.updatedAt).inDays;
      value += .5 / (1 + ageDays.clamp(0, 3650) / 180);
      return value;
    }

    final scores = {for (final note in notes) note.id: score(note)};
    notes.sort((a, b) {
      final rank = scores[b.id]!.compareTo(scores[a.id]!);
      return rank != 0
          ? rank
          : originalOrder[a.id]!.compareTo(originalOrder[b.id]!);
    });
    return notes;
  }

  /// Understands a phrase like "задачи на этой неделе" or "просроченное" or
  /// "тип:расход в марте": filters by type, status, class, date, and searches
  /// the remaining words. A plain phrase is an ordinary search.
  SmartSearchResult smartSearch(String raw, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final f = SearchQuery.parse(raw, at);
    if (f.isPlain) return SmartSearchResult(search(f.freeText), const []);

    Set<String>? classIds;
    if (f.classText != null) {
      final want = TextNorm.normalize(f.classText!);
      final c =
          classes()
              .where((c) => TextNorm.normalize(c.name) == want)
              .firstOrNull ??
          classes()
              .where((c) => TextNorm.normalize(c.name).startsWith(want))
              .firstOrNull;
      classIds = c == null ? <String>{} : descendantIds(c.id);
    }
    final today = DateTime(at.year, at.month, at.day);
    final pool = f.freeText.isEmpty
        ? allNotes(includeArchived: f.includeArchived)
        : search(f.freeText, includeArchived: f.includeArchived);
    final person = f.person == null ? null : TextNorm.tokens(f.person!);

    bool inRange(Note n) {
      final from = f.from ?? DateTime(1970), to = f.to ?? DateTime(2200);
      final ev = n.eventAt;
      if (ev != null) {
        if (n.repeat != 'none') {
          final next = ReminderRule(
            anchor: ev,
            repeat: ReminderPlanner.parseRepeat(n.repeat),
          ).nextOccurrenceAfter(from.subtract(const Duration(seconds: 1)));
          return next != null && next.isBefore(to);
        }
        return !ev.isBefore(from) && ev.isBefore(to);
      }
      // notes without a date: by when they were written, but only for the past
      return !to.isAfter(at) &&
          !n.createdAt.isBefore(from) &&
          n.createdAt.isBefore(to);
    }

    bool keep(Note n) {
      final k = NoteKinds.byId(n.kind);
      if (f.kinds.isNotEmpty && !f.kinds.contains(n.kind)) return false;
      if (f.statuses.isNotEmpty &&
          !(k.hasStatus && f.statuses.contains(n.status)))
        return false;
      if (f.overdue) {
        final ev = n.eventAt;
        if (!(k.hasStatus &&
            ev != null &&
            ev.isBefore(today) &&
            !NoteStatus.isFinished(n.status)))
          return false;
      }
      if (classIds != null && !n.classIds.any(classIds.contains)) return false;
      if ((f.from != null || f.to != null) && !inRange(n)) return false;
      if (f.months.isNotEmpty &&
          !f.months.contains((n.eventAt ?? n.createdAt).month))
        return false;
      if (person != null && person.isNotEmpty) {
        final hay = TextNorm.tokens(
          '${n.title} ${n.body} ${n.fields.values.join(' ')}',
        ).toSet();
        if (!person.every(hay.contains)) return false;
      }
      return true;
    }

    var found = pool.where(keep).toList();
    // the phrase was only words that look like a type or a status: try it as text
    if (found.isEmpty &&
        f.fromWords &&
        f.from == null &&
        f.to == null &&
        f.months.isEmpty &&
        f.classText == null) {
      return SmartSearchResult(
        search(raw, includeArchived: f.includeArchived),
        const [],
      );
    }
    if (f.from != null || f.to != null) {
      found.sort(
        (a, b) =>
            (a.eventAt ?? a.createdAt).compareTo(b.eventAt ?? b.createdAt),
      );
    }
    final explain = [
      ...f.explain,
      if (f.freeText.isNotEmpty) 'Слова: ${f.freeText}',
    ];
    return SmartSearchResult(found, explain);
  }

  /// Adds or updates a local history entry. Repeated searches keep one row
  /// and move it to the top without changing whether it is saved.
  void recordSearch(String raw) {
    final query = raw.trim();
    if (query.isEmpty) return;
    final at = _now();
    _tx(() {
      _db.execute(
        'INSERT INTO search_records(query, created_at, last_used) '
        'VALUES (?, ?, ?) '
        'ON CONFLICT(query) DO UPDATE SET last_used = excluded.last_used, '
        'use_count = search_records.use_count + 1',
        [query, at, at],
      );
      _pruneSearchHistory();
    });
  }

  /// Recent history and saved searches are stored locally in the app database.
  List<SearchRecord> searchRecords({required bool saved, int limit = 30}) {
    final rows = _db.select(
      'SELECT query, is_saved, last_used FROM search_records '
      'WHERE is_saved = ? ORDER BY last_used DESC LIMIT ?',
      [saved ? 1 : 0, limit.clamp(1, 100)],
    );
    return [
      for (final row in rows)
        SearchRecord(
          query: row['query'] as String,
          isSaved: (row['is_saved'] as int) == 1,
          lastUsed: DateTime.fromMillisecondsSinceEpoch(
            row['last_used'] as int,
          ),
        ),
    ];
  }

  bool isSearchSaved(String raw) {
    final rows = _db.select(
      'SELECT is_saved FROM search_records WHERE query = ?',
      [raw.trim()],
    );
    return rows.isNotEmpty && (rows.first['is_saved'] as int) == 1;
  }

  /// Saves an existing or new query; tapping it again removes it from saved.
  bool toggleSavedSearch(String raw) {
    final query = raw.trim();
    if (query.isEmpty) return false;
    final at = _now();
    return _tx(() {
      final rows = _db.select(
        'SELECT is_saved FROM search_records WHERE query = ?',
        [query],
      );
      if (rows.isEmpty) {
        _db.execute(
          'INSERT INTO search_records(query, is_saved, created_at, last_used) '
          'VALUES (?, 1, ?, ?)',
          [query, at, at],
        );
        return true;
      }
      final saved = (rows.first['is_saved'] as int) != 1;
      _db.execute(
        'UPDATE search_records SET is_saved = ?, last_used = ? WHERE query = ?',
        [saved ? 1 : 0, at, query],
      );
      _pruneSearchHistory();
      return saved;
    });
  }

  void deleteSearchRecord(String query) {
    _db.execute('DELETE FROM search_records WHERE query = ?', [query]);
  }

  void _pruneSearchHistory() {
    _db.execute(
      'DELETE FROM search_records WHERE is_saved = 0 AND query NOT IN ('
      'SELECT query FROM search_records WHERE is_saved = 0 '
      'ORDER BY last_used DESC LIMIT 30)',
    );
  }

  /// Finds notes whose words are close to the query words (typos, a missing
  /// letter, swapped letters). Slower than the index, so it is only the last step.
  List<Note> _fuzzySearch(List<String> tokens, bool includeArchived) {
    final scored = <MapEntry<String, int>>[];
    for (final r in _db.select(
      'SELECT note_id, title, body, keywords, classes FROM notes_fts',
    )) {
      final words =
          '${r['title']} ${r['body']} ${r['keywords']} ${r['classes']}'
              .split(' ')
              .where((w) => w.isNotEmpty);
      final score = TextNorm.fuzzyScore(tokens, words);
      if (score != null) scored.add(MapEntry(r['note_id'] as String, score));
    }
    scored.sort((a, b) => a.value.compareTo(b.value));
    return [
      for (final e in scored.take(60))
        for (final r in _db.select(
          'SELECT * FROM notes WHERE id = ? AND (archived = 0 OR ? = 1)',
          [e.key, includeArchived ? 1 : 0],
        ))
          _noteFromRow(r),
    ];
  }

  ResultSet _ftsQuery(String match, bool includeArchived) => _db.select(
    'SELECT n.* FROM notes_fts JOIN notes n ON n.id = notes_fts.note_id '
    'WHERE notes_fts MATCH ? AND (n.archived = 0 OR ? = 1) ORDER BY bm25(notes_fts)',
    [match, includeArchived ? 1 : 0],
  );

  // ------------------------------------------------------- batch operations

  /// Changes many notes at once. Notes of protected classes are skipped (their
  /// text is encrypted, only the editor can move it), and so are all notes when
  /// the target class is protected. Returns how many notes were skipped.
  int changeNotes(
    Iterable<String> ids, {
    String? primaryClassId,
    String? kind,
    String? status,
    bool? archived,
  }) {
    var skipped = 0;
    final targetProtected =
        primaryClassId != null && requiresEncryption([primaryClassId]);
    _tx(() {
      for (final id in ids) {
        if (primaryClassId != null &&
            (targetProtected || isNoteEncrypted(id))) {
          skipped++;
          continue;
        }
        if (kind != null)
          _db.execute('UPDATE notes SET kind = ? WHERE id = ?', [kind, id]);
        if (status != null) setStatus(id, status);
        if (archived != null)
          _db.execute('UPDATE notes SET archived = ? WHERE id = ?', [
            archived ? 1 : 0,
            id,
          ]);
        if (primaryClassId != null) {
          _db.execute(
            'UPDATE note_classes SET is_primary = 0 WHERE note_id = ? AND is_primary = 1',
            [id],
          );
          _db.execute(
            'INSERT INTO note_classes(note_id, class_id, is_primary) VALUES (?, ?, 1) '
            'ON CONFLICT(note_id, class_id) DO UPDATE SET is_primary = 1',
            [id, primaryClassId],
          );
        }
        _db.execute('UPDATE notes SET updated_at = ? WHERE id = ?', [
          _now(),
          id,
        ]);
        _reindex(id);
      }
    });
    return skipped;
  }

  void deleteNotes(Iterable<String> ids) {
    _tx(() {
      for (final id in ids) {
        deleteNote(id);
      }
    });
  }

  // --------------------------------------------------- task and note lifecycle

  /// Marks a note done. A repeating note (and a habit) is not finished: this
  /// occurrence is closed and the date moves to the next one. Every completion
  /// is remembered, the diagrams use them.
  void completeNote(String id, {DateTime? now}) {
    final at = now ?? DateTime.now();
    _tx(() {
      final r = _db.select(
        'SELECT kind, event_at, repeat_rule FROM notes WHERE id = ?',
        [id],
      );
      if (r.isEmpty) return;
      _db.execute('INSERT INTO completions(note_id, at) VALUES (?, ?)', [
        id,
        at.millisecondsSinceEpoch,
      ]);
      final eventMs = r.first['event_at'] as int?;
      final repeat = r.first['repeat_rule'] as String;
      if (r.first['kind'] == 'habit') {
        _db.execute('UPDATE notes SET updated_at = ? WHERE id = ?', [
          at.millisecondsSinceEpoch,
          id,
        ]);
        return;
      }
      if (repeat != 'none' && eventMs != null) {
        final current = DateTime.fromMillisecondsSinceEpoch(eventMs);
        final rule = ReminderRule(
          anchor: current,
          repeat: ReminderPlanner.parseRepeat(repeat),
        );
        final next = rule.nextOccurrenceAfter(
          at.isAfter(current) ? at : current,
        );
        if (next != null) {
          _db.execute(
            "UPDATE notes SET event_at = ?, status = 'open', done_at = NULL, updated_at = ? WHERE id = ?",
            [next.millisecondsSinceEpoch, at.millisecondsSinceEpoch, id],
          );
          return;
        }
      }
      _db.execute(
        "UPDATE notes SET status = 'done', done_at = ?, updated_at = ? WHERE id = ?",
        [at.millisecondsSinceEpoch, at.millisecondsSinceEpoch, id],
      );
    });
  }

  /// Sets a status by hand (open, in_progress, waiting, done, cancelled).
  void setStatus(String id, String status, {DateTime? now}) {
    final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
    _tx(() {
      if (status == 'done')
        _db.execute('INSERT INTO completions(note_id, at) VALUES (?, ?)', [
          id,
          at,
        ]);
      _db.execute(
        'UPDATE notes SET status = ?, done_at = ?, archived = 0, updated_at = ? WHERE id = ?',
        [status, status == 'done' ? at : null, at, id],
      );
    });
  }

  /// Takes a note out of the archive or out of "done" back to work.
  void reopenNote(String id) => setStatus(id, 'open');

  /// Moves the date of a note ("remind me later").
  void snoozeNote(String id, DateTime until) {
    _db.execute(
      "UPDATE notes SET event_at = ?, status = 'open', done_at = NULL, updated_at = ? WHERE id = ?",
      [until.millisecondsSinceEpoch, _now(), id],
    );
  }

  void setArchived(String id, bool archived) {
    _db.execute('UPDATE notes SET archived = ? WHERE id = ?', [
      archived ? 1 : 0,
      id,
    ]);
  }

  /// Moves finished work out of the way: done or cancelled notes after
  /// [doneAfterDays] days, and one-off events and meetings, conversations and
  /// trips after [pastEventDays] days. Nothing is deleted. Returns the count.
  int archiveFinished({
    DateTime? now,
    int doneAfterDays = 7,
    int pastEventDays = 30,
  }) {
    final at = now ?? DateTime.now();
    var n = 0;
    _tx(() {
      _db.execute(
        "UPDATE notes SET archived = 1 WHERE archived = 0 AND status IN ('done', 'cancelled') "
        'AND COALESCE(done_at, updated_at) < ?',
        [at.subtract(Duration(days: doneAfterDays)).millisecondsSinceEpoch],
      );
      n += _db.updatedRows;
      _db.execute(
        "UPDATE notes SET archived = 1 WHERE archived = 0 AND repeat_rule = 'none' "
        "AND kind IN ('event', 'meeting', 'conversation', 'trip') "
        'AND event_at IS NOT NULL AND event_at < ?',
        [at.subtract(Duration(days: pastEventDays)).millisecondsSinceEpoch],
      );
      n += _db.updatedRows;
    });
    return n;
  }

  /// Times a note was completed, for the given notes (diagrams).
  Map<String, List<DateTime>> completionTimes(Iterable<String> noteIds) {
    final out = <String, List<DateTime>>{};
    final ids = noteIds.toList();
    for (var i = 0; i < ids.length; i += 500) {
      final chunk = ids.sublist(i, min(i + 500, ids.length));
      final marks = List.filled(chunk.length, '?').join(',');
      for (final r in _db.select(
        'SELECT note_id, at FROM completions WHERE note_id IN ($marks) ORDER BY at',
        chunk,
      )) {
        (out[r['note_id'] as String] ??= []).add(
          DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
        );
      }
    }
    return out;
  }

  // ------------------------------------------------------------------ links

  static final _linkRe = RegExp(r'\[\[([^\[\]\n]{1,120})\]\]');

  /// `[[Title]]` in the text makes a link to the note with that title.
  void _syncLinks(String noteId, String body) {
    _db.execute("DELETE FROM note_links WHERE from_id = ? AND kind = 'ref'", [
      noteId,
    ]);
    final titles = {
      for (final m in _linkRe.allMatches(body)) TextNorm.normalize(m[1]!),
    };
    if (titles.isEmpty) return;
    final byTitle = <String, String>{};
    for (final r in _db.select('SELECT id, title FROM notes WHERE id != ?', [
      noteId,
    ])) {
      byTitle.putIfAbsent(
        TextNorm.normalize(r['title'] as String),
        () => r['id'] as String,
      );
    }
    for (final t in titles) {
      final to = byTitle[t];
      if (to != null) {
        _db.execute(
          "INSERT OR IGNORE INTO note_links(from_id, to_id, kind) VALUES (?, ?, 'ref')",
          [noteId, to],
        );
      }
    }
  }

  /// A typed link: ref, related, depends, part, source, next.
  void addLink(String from, String to, {String kind = 'related'}) {
    if (from == to) return;
    _db.execute(
      'INSERT OR IGNORE INTO note_links(from_id, to_id, kind) VALUES (?, ?, ?)',
      [from, to, kind],
    );
  }

  void removeLink(String from, String to, String kind) {
    _db.execute(
      'DELETE FROM note_links WHERE from_id = ? AND to_id = ? AND kind = ?',
      [from, to, kind],
    );
  }

  /// Links of a note in both directions (not archived notes only).
  List<NoteLink> linksOf(String id) => [
    for (final r in _db.select(
      'SELECT n.*, l.kind AS link_kind FROM note_links l JOIN notes n ON n.id = l.to_id '
      'WHERE l.from_id = ? AND n.archived = 0',
      [id],
    ))
      NoteLink(_noteFromRow(r), r['link_kind'] as String, true),
    for (final r in _db.select(
      'SELECT n.*, l.kind AS link_kind FROM note_links l JOIN notes n ON n.id = l.from_id '
      'WHERE l.to_id = ? AND n.archived = 0',
      [id],
    ))
      NoteLink(_noteFromRow(r), r['link_kind'] as String, false),
  ];

  /// Every link between two notes that are both out of the archive.
  List<RawLink> allLinks() => [
    for (final r in _db.select(
      'SELECT l.from_id, l.to_id, l.kind FROM note_links l '
      'JOIN notes a ON a.id = l.from_id JOIN notes b ON b.id = l.to_id '
      'WHERE a.archived = 0 AND b.archived = 0',
    ))
      RawLink(
        r['from_id'] as String,
        r['to_id'] as String,
        r['kind'] as String,
      ),
  ];

  /// Finds the shortest undirected link path from [fromId] to any target.
  /// The returned path includes both endpoints; empty means no reachable target.
  List<Note> linkPathToAny(String fromId, Iterable<String> targetIds) {
    final targets = targetIds.toSet()..remove(fromId);
    if (targets.isEmpty) return const [];
    final notes = {for (final note in allNotes()) note.id: note};
    if (!notes.containsKey(fromId)) return const [];
    final neighbors = <String, Set<String>>{};
    for (final link in allLinks()) {
      (neighbors[link.from] ??= {}).add(link.to);
      (neighbors[link.to] ??= {}).add(link.from);
    }
    final parent = <String, String?>{fromId: null};
    final queue = <String>[fromId];
    String? found;
    for (var i = 0; i < queue.length && found == null; i++) {
      for (final next in neighbors[queue[i]] ?? const <String>{}) {
        if (parent.containsKey(next)) continue;
        parent[next] = queue[i];
        if (targets.contains(next)) {
          found = next;
          break;
        }
        queue.add(next);
      }
    }
    if (found == null) return const [];
    final ids = <String>[];
    String? current = found;
    while (current != null) {
      ids.add(current);
      current = parent[current];
    }
    return [for (final id in ids.reversed) notes[id]!];
  }

  /// The class that catches notes saved without a class (quick capture).
  String inboxClassId() {
    final r = _db.select(
      "SELECT id FROM classes c WHERE name = 'Входящие' "
      'AND NOT EXISTS (SELECT 1 FROM class_parents p WHERE p.class_id = c.id) LIMIT 1',
    );
    if (r.isNotEmpty) return r.first['id'] as String;
    return createClass('Входящие', const [], color: 0xFFB8C0CC);
  }

  void setClassDefaultKind(String id, String? kind) {
    _db.execute('UPDATE classes SET default_kind = ? WHERE id = ?', [kind, id]);
  }

  // ------------------------------------------------------------- AI bridge

  String? get dbPath => _app.path;

  /// A dated copy of the database file before something risky (a big import).
  String? snapshot(String label) => _app.snapshot(label);

  int logAi(
    String client,
    String tool,
    String summary, {
    String? noteId,
    String? before,
  }) {
    _db.execute(
      'INSERT INTO ai_log(at, client, tool, summary, note_id, before) VALUES (?, ?, ?, ?, ?, ?)',
      [_now(), client, tool, summary, noteId, before],
    );
    return _db.lastInsertRowId;
  }

  List<AiLogEntry> aiLog({int limit = 60}) => [
    for (final r in _db.select(
      'SELECT * FROM ai_log ORDER BY id DESC LIMIT ?',
      [limit],
    ))
      AiLogEntry(
        id: r['id'] as int,
        at: DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
        client: r['client'] as String,
        tool: r['tool'] as String,
        summary: r['summary'] as String,
        noteId: r['note_id'] as String?,
        before: r['before'] as String?,
        undone: (r['undone'] as int) == 1,
      ),
  ];

  void markAiUndone(int id) =>
      _db.execute('UPDATE ai_log SET undone = 1 WHERE id = ?', [id]);

  /// Was this note created or changed by an AI (and not undone)?
  bool changedByAi(String noteId) => _db.select(
    'SELECT 1 FROM ai_log WHERE note_id = ? AND undone = 0 LIMIT 1',
    [noteId],
  ).isNotEmpty;

  int addProposal(String client, String tool, String payload, String summary) {
    _db.execute(
      'INSERT INTO ai_proposals(at, client, tool, payload, summary) VALUES (?, ?, ?, ?, ?)',
      [_now(), client, tool, payload, summary],
    );
    return _db.lastInsertRowId;
  }

  List<AiProposal> proposals({String status = 'pending'}) => [
    for (final r in _db.select(
      'SELECT * FROM ai_proposals WHERE status = ? ORDER BY id',
      [status],
    ))
      AiProposal(
        id: r['id'] as int,
        at: DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
        client: r['client'] as String,
        tool: r['tool'] as String,
        payload: r['payload'] as String,
        summary: r['summary'] as String,
        status: r['status'] as String,
      ),
  ];

  void setProposalStatus(int id, String status) => _db.execute(
    'UPDATE ai_proposals SET status = ? WHERE id = ?',
    [status, id],
  );

  /// A note by id (also from the archive), or null.
  Note? noteById(String id) {
    final r = _db.select('SELECT * FROM notes WHERE id = ?', [id]);
    return r.isEmpty ? null : _noteFromRow(r.first);
  }

  // ------------------------------------------------------- class lifecycle

  void renameClass(String id, String name) {
    _tx(() {
      _db.execute('UPDATE classes SET name = ? WHERE id = ?', [
        name.trim(),
        id,
      ]);
      for (final r in _db.select(
        'SELECT note_id FROM note_classes WHERE class_id = ?',
        [id],
      )) {
        _reindex(r['note_id'] as String);
      }
    });
  }

  /// Replaces all parents of a class. Cycles are rejected. An empty list makes
  /// the class a root.
  void setParents(String classId, List<String> parentIds) {
    for (final p in parentIds) {
      if (p == classId || descendantIds(classId).contains(p)) {
        throw ArgumentError(
          'A class cannot become a child of its own descendant.',
        );
      }
    }
    _tx(() {
      _db.execute('DELETE FROM class_parents WHERE class_id = ?', [classId]);
      for (final p in parentIds.toSet()) {
        _db.execute(
          'INSERT INTO class_parents(class_id, parent_id) VALUES (?, ?)',
          [classId, p],
        );
      }
    });
  }

  void removeParent(String classId, String parentId) {
    _db.execute(
      'DELETE FROM class_parents WHERE class_id = ? AND parent_id = ?',
      [classId, parentId],
    );
  }

  /// Changing the flag changes what is indexed (encrypted bodies are not),
  /// so the notes below are re-indexed. Existing notes are not re-encrypted
  /// here: the app does that through the vault.
  void setClassEncrypted(String id, bool encrypted) {
    _tx(() {
      _db.execute('UPDATE classes SET encrypted = ? WHERE id = ?', [
        encrypted ? 1 : 0,
        id,
      ]);
      for (final n in notesInClass(id)) {
        _reindex(n.id);
      }
    });
  }

  void setClassLeadMinutes(String id, List<int>? minutes) {
    _db.execute('UPDATE classes SET lead_minutes = ? WHERE id = ?', [
      _encodeLead(minutes),
      id,
    ]);
  }

  /// Deletes a class. Its subclasses move up to its parents. Notes whose main
  /// class it was move to [moveNotesTo], or to its first parent; with neither
  /// they stay without a class (they appear next to the core).
  void deleteClass(String id, {String? moveNotesTo}) {
    _tx(() {
      final parents = [
        for (final r in _db.select(
          'SELECT parent_id FROM class_parents WHERE class_id = ?',
          [id],
        ))
          r['parent_id'] as String,
      ];
      final target = moveNotesTo ?? (parents.isEmpty ? null : parents.first);
      for (final r in _db.select(
        'SELECT class_id FROM class_parents WHERE parent_id = ?',
        [id],
      )) {
        for (final p in parents) {
          _db.execute(
            'INSERT OR IGNORE INTO class_parents(class_id, parent_id) VALUES (?, ?)',
            [r['class_id'], p],
          );
        }
      }
      final affected = [
        for (final r in _db.select(
          'SELECT note_id, is_primary FROM note_classes WHERE class_id = ?',
          [id],
        ))
          [r['note_id'] as String, (r['is_primary'] as int) == 1],
      ];
      if (target != null) {
        for (final a in affected) {
          _db.execute(
            'INSERT OR IGNORE INTO note_classes(note_id, class_id, is_primary) VALUES (?, ?, 0)',
            [a[0], target],
          );
          if (a[1] as bool)
            _db.execute(
              'UPDATE note_classes SET is_primary = 1 WHERE note_id = ? AND class_id = ?',
              [a[0], target],
            );
        }
      }
      _db.execute('DELETE FROM classes WHERE id = ?', [id]);
      for (final a in affected) {
        final id2 = a[0] as String;
        final has = _db.select(
          'SELECT 1 FROM note_classes WHERE note_id = ? AND is_primary = 1',
          [id2],
        );
        if (has.isEmpty) {
          _db.execute(
            'UPDATE note_classes SET is_primary = 1 WHERE rowid = (SELECT MIN(rowid) FROM note_classes WHERE note_id = ?)',
            [id2],
          );
        }
        _reindex(id2);
      }
    });
  }

  /// Creates a class with a known id, or updates it. Used by import and sync.
  void upsertClass({
    required String id,
    required String name,
    required List<String> parentIds,
    int color = 0xFF9BB7FF,
    bool encrypted = false,
    List<int>? leadMinutes,
    String? defaultKind,
  }) {
    _tx(() {
      _db.execute(
        'INSERT INTO classes(id, name, color, encrypted, lead_minutes, default_kind, created_at) VALUES (?, ?, ?, ?, ?, ?, ?) '
        'ON CONFLICT(id) DO UPDATE SET name = excluded.name, color = excluded.color, '
        '  encrypted = excluded.encrypted, lead_minutes = excluded.lead_minutes, default_kind = excluded.default_kind',
        [
          id,
          name,
          color,
          encrypted ? 1 : 0,
          _encodeLead(leadMinutes),
          defaultKind,
          _now(),
        ],
      );
      _db.execute('DELETE FROM class_parents WHERE class_id = ?', [id]);
      for (final p in parentIds.toSet()) {
        if (p != id)
          _db.execute(
            'INSERT OR IGNORE INTO class_parents(class_id, parent_id) VALUES (?, ?)',
            [id, p],
          );
      }
    });
  }

  // -------------------------------------------------------------- protection

  /// True if any of these classes, or any class above them, is protected.
  bool requiresEncryption(Iterable<String> classIds) {
    final seen = <String>{};
    final queue = [...classIds];
    while (queue.isNotEmpty) {
      final id = queue.removeLast();
      if (!seen.add(id)) continue;
      final r = _db.select('SELECT encrypted FROM classes WHERE id = ?', [id]);
      if (r.isNotEmpty && (r.first['encrypted'] as int) == 1) return true;
      for (final p in _db.select(
        'SELECT parent_id FROM class_parents WHERE class_id = ?',
        [id],
      )) {
        queue.add(p['parent_id'] as String);
      }
    }
    return false;
  }

  // -------------------------------------------------------------- reminders

  /// Lead times in minutes for a note: its own, else the nearest class that
  /// has some (the main class first, then its ancestors), else a day before
  /// and at the time.
  List<int> effectiveLeadMinutes(Note n) {
    if (n.leadMinutes != null) return n.leadMinutes!;
    final seen = <String>{};
    final queue = <String>[
      if (n.primaryClassId != null) n.primaryClassId!,
      ...n.classIds,
    ];
    while (queue.isNotEmpty) {
      final id = queue.removeAt(0);
      if (!seen.add(id)) continue;
      final r = _db.select('SELECT lead_minutes FROM classes WHERE id = ?', [
        id,
      ]);
      if (r.isEmpty) continue;
      final lead = _decodeLead(r.first['lead_minutes'] as String?);
      if (lead != null) return lead;
      for (final p in _db.select(
        'SELECT parent_id FROM class_parents WHERE class_id = ?',
        [id],
      )) {
        queue.add(p['parent_id'] as String);
      }
    }
    return const [1440, 0];
  }

  // ----------------------------------------------------------------- index

  /// Puts the note into the full-text index as stemmed words. Bodies of notes
  /// in encrypted classes are never indexed.
  void _reindex(String noteId) {
    final r = _db.select(
      'SELECT title, body, keywords FROM notes WHERE id = ?',
      [noteId],
    );
    _db.execute('DELETE FROM notes_fts WHERE note_id = ?', [noteId]);
    if (r.isEmpty) return;
    final names = [
      for (final c in _db.select(
        'SELECT c.name FROM note_classes nc JOIN classes c ON c.id = nc.class_id WHERE nc.note_id = ?',
        [noteId],
      ))
        c['name'] as String,
    ];
    final body = isNoteEncrypted(noteId) ? '' : r.first['body'] as String;
    _db.execute(
      'INSERT INTO notes_fts(note_id, title, body, keywords, classes) VALUES (?, ?, ?, ?, ?)',
      [
        noteId,
        TextNorm.indexText(r.first['title'] as String),
        TextNorm.indexText(body),
        TextNorm.indexText(r.first['keywords'] as String),
        TextNorm.indexText(names.join(' ')),
      ],
    );
  }

  /// Rebuilds the whole search index (after a schema change or a bulk import).
  void reindexAll() {
    _tx(() {
      _db.execute('DELETE FROM notes_fts');
      for (final r in _db.select('SELECT id FROM notes')) {
        _reindex(r['id'] as String);
      }
    });
  }

  // ---------------------------------------------------------------- helpers

  static Map<String, Object?> _decodeFields(String s) {
    try {
      final v = jsonDecode(s);
      return v is Map ? Map<String, Object?>.from(v) : {};
    } catch (_) {
      return {};
    }
  }

  static String? _encodeLead(List<int>? l) => l?.join(',');

  static List<int>? _decodeLead(String? s) {
    if (s == null) return null;
    if (s.isEmpty) return const [];
    return [for (final x in s.split(',')) int.parse(x)];
  }

  Note _noteFromRow(Row r, [List<Row>? preloaded]) {
    final id = r['id'] as String;
    final links =
        preloaded ??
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
      kind: r['kind'] as String,
      status: r['status'] as String,
      doneAt: (r['done_at'] as int?) == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(r['done_at'] as int),
      fields: _decodeFields(r['fields'] as String),
      archived: (r['archived'] as int) == 1,
      repeat: r['repeat_rule'] as String,
      leadMinutes: _decodeLead(r['lead_minutes'] as String?),
      keywords: r['keywords'] as String,
      id: id,
      title: r['title'] as String,
      body: r['body'] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(r['updated_at'] as int),
      eventAt: eventAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(eventAt),
      primaryClassId: primary,
      classIds: classIds,
    );
  }
}
