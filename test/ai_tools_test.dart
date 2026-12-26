import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/data/database.dart';
import 'package:nexus/data/repository.dart';
import 'package:nexus/services/ai_tools.dart';

bool _sqliteAvailable() {
  try {
    AppDatabase.openInMemory().close();
    return true;
  } catch (_) {
    return false;
  }
}

void main() {
  final skip = _sqliteAvailable()
      ? null
      : 'native sqlite3 library not found (CI installs libsqlite3)';
  void t(String name, dynamic Function() body) => test(name, body, skip: skip);

  late Repository repo;
  late String study, home, secret;
  setUp(() {
    if (skip != null) return;
    repo = Repository(AppDatabase.openInMemory());
    study = repo.createClass('Учёба', const []);
    home = repo.createClass('Дом', const []);
    secret = repo.createClass('Секреты', const [], encrypted: true);
    repo.saveNote(
        title: 'Конспект: алгоритмы',
        body: 'сортировки и графы',
        primaryClassId: study,
        kind: 'note');
    repo.saveNote(
        title: 'Пароль от почты', body: 'enc:v1:xxxx', primaryClassId: secret);
  });

  AiTools tools(AiMode mode, {Set<String> classes = const {}}) => AiTools(
      repo, AiPolicy(mode: mode, allowedClassIds: classes, client: 'test'));

  t('read mode searches and reads but refuses to change', () {
    final t = tools(AiMode.read);
    final found = t.call('search_notes', {'query': 'алгоритмы'}) as List;
    expect(found, hasLength(1));
    expect(() => t.call('create_note', {'title': 'x'}),
        throwsA(isA<AiToolError>()));
    expect(repo.allNotes(), hasLength(2));
  });

  t('protected notes show a title but never a body', () {
    final t = tools(AiMode.read);
    final id =
        repo.allNotes().firstWhere((n) => n.title.startsWith('Пароль')).id;
    final n = t.call('get_note', {'id': id}) as Map;
    expect(n['protected'], isTrue);
    expect(n.containsKey('body'), isFalse);
    expect(n.containsKey('snippet'), isFalse);
  });

  t('writing into a protected class is refused', () {
    final t = tools(AiMode.write);
    expect(() => t.call('create_note', {'title': 'x', 'class': 'Секреты'}),
        throwsA(isA<AiToolError>()));
  });

  t('propose mode saves a proposal and changes nothing until it is accepted',
      () {
    final t = tools(AiMode.propose);
    final r = t.call('create_note', {
      'title': 'Купить молоко',
      'class': 'Дом',
      'kind': 'task',
      'event_at': '2026-12-20T09:00'
    }) as Map;
    expect(r['status'], 'proposed');
    expect(repo.allNotes(), hasLength(2));
    final p = repo.proposals().single;
    tools(AiMode.write).applyProposal(p);
    final n = repo.allNotes().firstWhere((n) => n.title == 'Купить молоко');
    expect(n.kind, 'task');
    expect(n.primaryClassId, home);
    expect(n.eventAt, DateTime(2026, 12, 20, 9));
    expect(repo.proposals(), isEmpty);
    expect(repo.changedByAi(n.id), isTrue);
  });

  t('write mode applies at once, logs, and can be undone', () {
    final t = tools(AiMode.write);
    final made =
        t.call('create_note', {'title': 'Идея', 'class': 'Дом'}) as Map;
    final id = made['id'] as String;
    t.call('update_note', {'id': id, 'title': 'Другая идея', 'body': 'текст'});
    expect(repo.noteById(id)!.title, 'Другая идея');

    final log = repo.aiLog();
    expect(log.map((e) => e.tool), ['update_note', 'create_note']);
    t.undo(log.first);
    expect(repo.noteById(id)!.title, 'Идея');
    t.undo(log.last);
    expect(repo.noteById(id), isNull);
    expect(repo.aiLog().every((e) => e.undone), isTrue);
  });

  t('complete_note and link_notes work and undo', () {
    final t = tools(AiMode.write);
    final a = (t.call(
            'create_note', {'title': 'Сделать', 'class': 'Дом', 'kind': 'task'})
        as Map)['id'] as String;
    final b = (t.call('create_note', {
      'title': 'Проект',
      'class': 'Дом',
      'kind': 'project'
    }) as Map)['id'] as String;
    t.call('complete_note', {'id': a});
    expect(repo.noteById(a)!.status, 'done');
    t.call('link_notes', {'from': a, 'to': b, 'kind': 'part'});
    expect(repo.linksOf(a).single.kind, 'part');
    for (final e in repo.aiLog()) {
      if (AiTools.canUndo(e) &&
          {'complete_note', 'link_notes'}.contains(e.tool)) {
        t.undo(e);
      }
    }
    expect(repo.noteById(a)!.status, 'open');
    expect(repo.linksOf(a), isEmpty);
  });

  t('allowed classes hide everything else', () {
    final t = tools(AiMode.write, classes: {study});
    expect((t.call('search_notes', {'query': 'пароль'}) as List), isEmpty);
    expect(() => t.call('create_note', {'title': 'x', 'class': 'Дом'}),
        throwsA(isA<AiToolError>()));
    final classes = t.call('list_classes', {}) as List;
    expect(classes.map((c) => (c as Map)['name']), ['Учёба']);
  });

  t('list_kinds and unknown tools', () {
    final t = tools(AiMode.read);
    expect(
        (t.call('list_kinds', {}) as List)
            .any((k) => (k as Map)['id'] == 'task'),
        isTrue);
    expect(() => t.call('delete_everything', {}), throwsA(isA<AiToolError>()));
  });
}
