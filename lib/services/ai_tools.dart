import 'dart:convert';

import '../data/models.dart';
import '../data/repository.dart';
import '../domain/note_kinds.dart';
import '../domain/reminder_planner.dart';
import '../domain/text_norm.dart';

/// Pure Dart on purpose (no Flutter): the same code runs inside the command
/// line tool that AI clients talk to (`bin/nexus_mcp.dart`) and inside the app
/// (accepting a proposal, undoing a change).

/// What an AI client may do.
enum AiMode {
  /// Search and read only.
  read,

  /// Searching and reading work; every change is only saved as a proposal,
  /// the user accepts it in the app.
  propose,

  /// Changes are made at once and written to the log (they can be undone).
  write,
}

class AiPolicy {
  const AiPolicy(
      {this.mode = AiMode.read,
      this.allowedClassIds = const {},
      this.client = 'ai'});

  final AiMode mode;

  /// Only these classes (and everything below them) are visible. Empty: all.
  final Set<String> allowedClassIds;
  final String client;
}

/// A problem the AI should be told about in words (not a crash).
class AiToolError implements Exception {
  AiToolError(this.message);
  final String message;
  @override
  String toString() => message;
}

class ToolSpec {
  const ToolSpec(this.name, this.description, this.properties,
      {this.required = const [], this.writes = false});
  final String name;
  final String description;
  final Map<String, Object?> properties;
  final List<String> required;
  final bool writes;

  Map<String, Object?> toJson() => {
        'name': name,
        'description': description,
        'inputSchema': {
          'type': 'object',
          'properties': properties,
          if (required.isNotEmpty) 'required': required
        },
      };
}

class AiTools {
  static const contractVersion = '1.0.0';

  AiTools(this.repo, this.policy) {
    if (policy.allowedClassIds.isNotEmpty) {
      for (final id in policy.allowedClassIds) {
        _allowed.addAll(repo.descendantIds(id));
      }
    }
  }

  final Repository repo;
  final AiPolicy policy;
  final _allowed = <String>{};

  static const _str = {'type': 'string'};
  static const _fieldsDoc = {
    'type': 'object',
    'description':
        'Значения полей типа заметки, ключ: значение (см. list_kinds)'
  };

  static const specs = <ToolSpec>[
    ToolSpec(
        'search_notes',
        'Ищет заметки по словам (с формами слов и опечатками). Без запроса возвращает последние.',
        {
          'query': _str,
          'kind': {
            'type': 'string',
            'description': 'Тип заметки, например task'
          },
          'limit': {'type': 'integer'},
        }),
    ToolSpec(
        'get_note', 'Читает заметку целиком: текст, поля, связи.', {'id': _str},
        required: ['id']),
    ToolSpec('list_classes', 'Дерево классов с числом заметок.', {}),
    ToolSpec('list_kinds', 'Типы заметок и их поля.', {}),
    ToolSpec('upcoming', 'Ближайшие события и просроченные задачи.', {
      'days': {'type': 'integer'}
    }),
    ToolSpec(
      'create_note',
      'Создаёт заметку. Класс можно назвать по имени или id; без класса заметка попадёт во «Входящие».',
      {
        'title': _str,
        'body': _str,
        'class': {'type': 'string', 'description': 'Имя или id класса'},
        'kind': {'type': 'string', 'description': 'Тип, см. list_kinds'},
        'event_at': {
          'type': 'string',
          'description': 'Дата и время, ISO, например 2026-12-20T09:00'
        },
        'repeat': {
          'type': 'string',
          'enum': ['none', 'daily', 'weekly', 'monthly', 'yearly']
        },
        'fields': _fieldsDoc,
      },
      required: ['title'],
      writes: true,
    ),
    ToolSpec(
      'update_note',
      'Меняет заметку. Передавай только то, что нужно изменить. Пустая строка в event_at убирает дату.',
      {
        'id': _str,
        'title': _str,
        'body': _str,
        'class': _str,
        'kind': _str,
        'status': {
          'type': 'string',
          'enum': ['open', 'in_progress', 'waiting', 'done', 'cancelled']
        },
        'event_at': _str,
        'repeat': {
          'type': 'string',
          'enum': ['none', 'daily', 'weekly', 'monthly', 'yearly']
        },
        'fields': _fieldsDoc,
        'keywords': _str,
      },
      required: ['id'],
      writes: true,
    ),
    ToolSpec(
        'complete_note',
        'Отмечает задачу выполненной (повторяющаяся переходит на следующую дату).',
        {'id': _str},
        required: ['id'],
        writes: true),
    ToolSpec('create_class', 'Создаёт класс (подкласс, если указан parent).',
        {'name': _str, 'parent': _str},
        required: ['name'], writes: true),
    ToolSpec(
        'link_notes',
        'Связывает две заметки. kind: ref, related, depends, part, source, next.',
        {'from': _str, 'to': _str, 'kind': _str},
        required: ['from', 'to'],
        writes: true),
  ];

  static bool isWrite(String tool) =>
      specs.any((s) => s.name == tool && s.writes);

  /// Runs a tool and returns something JSON can carry.
  Object? call(String name, Map<String, Object?> args) {
    switch (name) {
      case 'search_notes':
        return _search(args);
      case 'get_note':
        return _get(args);
      case 'list_classes':
        return _classes();
      case 'list_kinds':
        return [
          for (final k in NoteKinds.all)
            {
              'id': k.id,
              'name': k.name,
              'group': k.group.title,
              'hasDate': k.hasDate,
              'hasStatus': k.hasStatus,
              'fields': [
                for (final f in k.fields)
                  {
                    'key': f.key,
                    'label': f.label,
                    'type': f.type.name,
                    if (f.choices.isNotEmpty) 'choices': f.choices
                  },
              ],
            },
        ];
      case 'upcoming':
        return _upcoming(args);
    }
    if (!isWrite(name)) throw AiToolError('Нет такого инструмента: $name');
    if (policy.mode == AiMode.read) {
      throw AiToolError(
          'Нейросеть подключена только для чтения. Владелец может включить режим propose (предложения) или write.');
    }
    final summary = validate(name, args);
    if (policy.mode == AiMode.propose) {
      final id =
          repo.addProposal(policy.client, name, jsonEncode(args), summary);
      return {
        'status': 'proposed',
        'proposalId': id,
        'message':
            'Предложение сохранено. Владелец принимает его в приложении: «Настройки → Нейросеть».'
      };
    }
    return apply(name, args);
  }

  // ---------------------------------------------------------------- reading

  bool _visible(Note n) =>
      _allowed.isEmpty || n.classIds.any(_allowed.contains);

  bool _protected(Note n) => repo.requiresEncryption(n.classIds);

  Map<String, Object?> _noteJson(Note n, {bool full = false}) {
    final names = {for (final c in repo.classes()) c.id: c.name};
    final prot = _protected(n);
    return {
      'id': n.id,
      'title': n.title,
      'kind': n.kind,
      'status': n.status,
      'class': names[n.primaryClassId],
      'classes': [for (final id in n.classIds) names[id]],
      if (n.eventAt != null) 'eventAt': n.eventAt!.toIso8601String(),
      if (n.repeat != 'none') 'repeat': n.repeat,
      if (n.fields.isNotEmpty) 'fields': n.fields,
      if (n.archived) 'archived': true,
      if (prot) 'protected': true,
      if (!prot && n.body.isNotEmpty)
        (full ? 'body' : 'snippet'): full || n.body.length <= 200
            ? n.body
            : '${n.body.substring(0, 200)}…',
      if (prot) 'note': 'Класс защищён: текст недоступен нейросети',
    };
  }

  Object? _search(Map<String, Object?> a) {
    final q = (a['query'] as String?)?.trim() ?? '';
    final kind = a['kind'] as String?;
    final limit = ((a['limit'] as num?)?.toInt() ?? 20).clamp(1, 100);
    final found = q.isEmpty ? repo.allNotes() : repo.smartSearch(q).notes;
    return [
      for (final n in found
          .where((n) => _visible(n) && (kind == null || n.kind == kind))
          .take(limit))
        _noteJson(n),
    ];
  }

  Object? _get(Map<String, Object?> a) {
    final n = repo.noteById(_str0(a, 'id'));
    if (n == null || !_visible(n)) throw AiToolError('Заметка не найдена');
    final links = [
      for (final l in repo.linksOf(n.id))
        {
          'id': l.other.id,
          'title': l.other.title,
          'kind': l.kind,
          'direction': l.outgoing ? 'out' : 'in'
        },
    ];
    return {..._noteJson(n, full: true), 'links': links};
  }

  Object? _classes() {
    final counts = repo.primaryCounts();
    final byId = {for (final c in repo.classes()) c.id: c};
    return [
      for (final c in byId.values)
        if (_allowed.isEmpty || _allowed.contains(c.id))
          {
            'id': c.id,
            'name': c.name,
            'parents': [for (final p in c.parentIds) byId[p]?.name],
            'notes': counts[c.id] ?? 0,
            if (c.defaultKind != null) 'defaultKind': c.defaultKind,
            if (repo.requiresEncryption([c.id])) 'protected': true,
          },
    ];
  }

  Object? _upcoming(Map<String, Object?> a) {
    final days = ((a['days'] as num?)?.toInt() ?? 30).clamp(1, 365);
    final now = DateTime.now();
    final notes = repo.datedNotes().where(_visible).toList();
    Map<String, Object?> row(UpcomingEvent e) =>
        {..._noteJson(e.note), 'at': e.at.toIso8601String()};
    return {
      'overdue': [for (final e in ReminderPlanner.overdue(notes, now)) row(e)],
      'upcoming': [
        for (final e in ReminderPlanner.upcoming(notes, now, days: days)) row(e)
      ],
    };
  }

  // ---------------------------------------------------------------- writing

  static String _str0(Map<String, Object?> a, String key) {
    final v = a[key];
    if (v is! String || v.trim().isEmpty)
      throw AiToolError('Нужен параметр «$key»');
    return v.trim();
  }

  /// A class by id or by name.
  String? _classRef(Object? ref) {
    if (ref is! String || ref.trim().isEmpty) return null;
    final classes = repo.classes();
    final r = ref.trim();
    for (final c in classes) {
      if (c.id == r) return c.id;
    }
    final n = TextNorm.normalize(r);
    for (final c in classes) {
      if (TextNorm.normalize(c.name) == n) return c.id;
    }
    throw AiToolError('Нет класса «$r». Список классов: list_classes');
  }

  void _checkClass(String classId) {
    if (_allowed.isNotEmpty && !_allowed.contains(classId))
      throw AiToolError('Этот класс закрыт для нейросети');
    if (repo.requiresEncryption([classId]))
      throw AiToolError(
          'Класс защищён: нейросеть не пишет в защищённые классы');
  }

  Note _noteToEdit(String id) {
    final n = repo.noteById(id);
    if (n == null || !_visible(n)) throw AiToolError('Заметка не найдена');
    if (_protected(n))
      throw AiToolError('Заметка в защищённом классе: нейросеть её не меняет');
    return n;
  }

  /// Checks a change without making it; returns a one-line description.
  String validate(String tool, Map<String, Object?> a) {
    switch (tool) {
      case 'create_note':
        final title = _str0(a, 'title');
        final cid = _classRef(a['class']);
        if (cid != null) _checkClass(cid);
        _date(a['event_at']);
        return 'Создать заметку «$title»${cid == null ? ' во «Входящие»' : ' в классе «${repo.classes().firstWhere((c) => c.id == cid).name}»'}';
      case 'update_note':
        final n = _noteToEdit(_str0(a, 'id'));
        final cid = _classRef(a['class']);
        if (cid != null) _checkClass(cid);
        _date(a['event_at']);
        final parts = [
          for (final k in const [
            'title',
            'body',
            'class',
            'kind',
            'status',
            'event_at',
            'repeat',
            'fields',
            'keywords'
          ])
            if (a.containsKey(k)) k
        ];
        return 'Изменить «${n.title}»: ${parts.join(', ')}';
      case 'complete_note':
        return 'Отметить выполненной «${_noteToEdit(_str0(a, 'id')).title}»';
      case 'create_class':
        final parent = _classRef(a['parent']);
        if (parent != null && _allowed.isNotEmpty && !_allowed.contains(parent))
          throw AiToolError('Родитель закрыт для нейросети');
        return 'Создать класс «${_str0(a, 'name')}»';
      case 'link_notes':
        final f = repo.noteById(_str0(a, 'from')),
            t = repo.noteById(_str0(a, 'to'));
        if (f == null || t == null || !_visible(f) || !_visible(t))
          throw AiToolError('Заметка не найдена');
        return 'Связать «${f.title}» → «${t.title}»';
    }
    throw AiToolError('Нет такого инструмента: $tool');
  }

  static DateTime? _date(Object? v) {
    if (v == null) return null;
    if (v is! String) throw AiToolError('event_at: нужна строка в формате ISO');
    if (v.trim().isEmpty) return null;
    final d = DateTime.tryParse(v.trim());
    if (d == null)
      throw AiToolError(
          'event_at: не понял дату «$v», нужен формат 2026-12-20T09:00');
    return d;
  }

  static const _repeats = {'none', 'daily', 'weekly', 'monthly', 'yearly'};

  /// Snapshot of a note as JSON, to restore it on undo.
  static String snapshot(Note n) => jsonEncode({
        'title': n.title,
        'body': n.body,
        'kind': n.kind,
        'status': n.status,
        'eventAt': n.eventAt?.millisecondsSinceEpoch,
        'repeat': n.repeat,
        'fields': n.fields,
        'keywords': n.keywords,
        'classIds': n.classIds,
        'primary': n.primaryClassId,
        'archived': n.archived,
        'doneAt': n.doneAt?.millisecondsSinceEpoch,
      });

  /// Makes the change and writes it to the log. Used for `write` mode and when
  /// the user accepts a proposal.
  Map<String, Object?> apply(String tool, Map<String, Object?> a) {
    final summary = validate(tool, a);
    final client = policy.client;
    switch (tool) {
      case 'create_note':
        final cid = _classRef(a['class']) ?? repo.inboxClassId();
        final kind =
            a['kind'] is String && NoteKinds.exists(a['kind'] as String)
                ? a['kind'] as String
                : 'note';
        final repeat =
            _repeats.contains(a['repeat']) ? a['repeat'] as String : 'none';
        final id = repo.saveNote(
          title: _str0(a, 'title'),
          body: (a['body'] as String?) ?? '',
          primaryClassId: cid,
          kind: kind,
          eventAt: _date(a['event_at']),
          repeat: repeat,
          fields: a['fields'] is Map
              ? Map<String, Object?>.from(a['fields'] as Map)
              : null,
        );
        repo.logAi(client, tool, summary, noteId: id);
        return {'status': 'done', 'id': id};
      case 'update_note':
        final n = _noteToEdit(_str0(a, 'id'));
        final before = snapshot(n);
        final cid = _classRef(a['class']) ?? n.primaryClassId!;
        final fields = {
          ...n.fields,
          if (a['fields'] is Map)
            ...Map<String, Object?>.from(a['fields'] as Map)
        };
        repo.saveNote(
          id: n.id,
          title: a['title'] is String ? (a['title'] as String).trim() : n.title,
          body: a['body'] is String ? a['body'] as String : n.body,
          primaryClassId: cid,
          extraClassIds: [
            for (final c in n.classIds)
              if (c != n.primaryClassId && c != cid) c
          ],
          eventAt: a.containsKey('event_at') ? _date(a['event_at']) : n.eventAt,
          repeat:
              _repeats.contains(a['repeat']) ? a['repeat'] as String : n.repeat,
          leadMinutes: n.leadMinutes,
          keywords:
              a['keywords'] is String ? a['keywords'] as String : n.keywords,
          kind: a['kind'] is String && NoteKinds.exists(a['kind'] as String)
              ? a['kind'] as String
              : n.kind,
          status: a['status'] is String && NoteStatus.all.contains(a['status'])
              ? a['status'] as String
              : null,
          fields: fields,
        );
        repo.logAi(client, tool, summary, noteId: n.id, before: before);
        return {'status': 'done', 'id': n.id};
      case 'complete_note':
        final n = _noteToEdit(_str0(a, 'id'));
        final before = snapshot(n);
        repo.completeNote(n.id);
        repo.logAi(client, tool, summary, noteId: n.id, before: before);
        return {'status': 'done', 'id': n.id};
      case 'create_class':
        final parent = _classRef(a['parent']);
        final id =
            repo.createClass(_str0(a, 'name'), [if (parent != null) parent]);
        repo.logAi(client, tool, summary);
        return {'status': 'done', 'id': id};
      case 'link_notes':
        final kind = (a['kind'] as String?)?.trim().isNotEmpty == true
            ? (a['kind'] as String).trim()
            : 'related';
        repo.addLink(_str0(a, 'from'), _str0(a, 'to'), kind: kind);
        repo.logAi(client, tool, summary,
            before:
                jsonEncode({'from': a['from'], 'to': a['to'], 'kind': kind}));
        return {'status': 'done'};
    }
    throw AiToolError('Нет такого инструмента: $tool');
  }

  /// The user accepts a proposal in the app.
  Map<String, Object?> applyProposal(AiProposal p) {
    final result =
        apply(p.tool, Map<String, Object?>.from(jsonDecode(p.payload) as Map));
    repo.setProposalStatus(p.id, 'accepted');
    return result;
  }

  /// Can this log entry be undone?
  static bool canUndo(AiLogEntry e) =>
      !e.undone &&
      const {'create_note', 'update_note', 'complete_note', 'link_notes'}
          .contains(e.tool);

  /// Undoes a change of an AI. A created note is deleted, a changed note gets
  /// back what it was, a link is removed.
  void undo(AiLogEntry e) {
    if (!canUndo(e)) throw AiToolError('Это изменение нельзя откатить');
    switch (e.tool) {
      case 'create_note':
        if (e.noteId != null) repo.deleteNote(e.noteId!);
      case 'update_note' || 'complete_note':
        final snap = jsonDecode(e.before ?? '{}') as Map<String, dynamic>;
        final id = e.noteId;
        if (id == null || snap['primary'] == null)
          throw AiToolError('Нет сохранённого состояния');
        final classes = (snap['classIds'] as List).cast<String>();
        final primary = snap['primary'] as String;
        repo.saveNote(
          id: id,
          title: snap['title'] as String,
          body: snap['body'] as String,
          primaryClassId: primary,
          extraClassIds: [
            for (final c in classes)
              if (c != primary) c
          ],
          eventAt: snap['eventAt'] == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(snap['eventAt'] as int),
          repeat: snap['repeat'] as String,
          keywords: snap['keywords'] as String,
          kind: snap['kind'] as String,
          status: snap['status'] as String,
          fields: Map<String, Object?>.from(snap['fields'] as Map),
          archived: snap['archived'] as bool,
          doneAt: snap['doneAt'] == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(snap['doneAt'] as int),
        );
      case 'link_notes':
        final b = jsonDecode(e.before ?? '{}') as Map<String, dynamic>;
        repo.removeLink(
            b['from'] as String, b['to'] as String, b['kind'] as String);
    }
    repo.markAiUndone(e.id);
  }
}
