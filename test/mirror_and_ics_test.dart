import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/data/database.dart';
import 'package:nexus/data/repository.dart';
import 'package:nexus/services/ics_import.dart';
import 'package:nexus/services/markdown_mirror.dart';

bool _sqliteAvailable() {
  try {
    AppDatabase.openInMemory().close();
    return true;
  } catch (_) {
    return false;
  }
}

void main() {
  final skip = _sqliteAvailable() ? null : 'native sqlite3 library not found (CI installs libsqlite3)';

  test('markdown export and import round trip', () async {
    final a = Repository(AppDatabase.openInMemory());
    final root = a.createClass('События', const []);
    final sub = a.createClass('Дни рождения', [root]);
    a.setClassLeadMinutes(sub, [10080, 0]);
    a.saveNote(
      id: 'n1',
      title: 'День рождения мамы',
      body: 'Заказать цветы\nс доставкой',
      primaryClassId: sub,
      extraClassIds: [root],
      eventAt: DateTime(2027, 3, 12, 9),
      repeat: 'yearly',
      keywords: 'мама',
    );

    final dir = await Directory.systemTemp.createTemp('sb_mirror');
    addTearDown(() => dir.delete(recursive: true));
    final out = await MarkdownMirror.exportTo(dir, a);
    expect(out.notes, 1);

    final b = Repository(AppDatabase.openInMemory());
    final report = await MarkdownMirror.importFrom(dir, b);
    expect(report.errors, isEmpty);
    expect(report.notes, 1);

    final n = b.allNotes().single;
    expect(n.title, 'День рождения мамы');
    expect(n.body, 'Заказать цветы\nс доставкой');
    expect(n.eventAt, DateTime(2027, 3, 12, 9));
    expect(n.repeat, 'yearly');
    expect(n.classIds.toSet(), {root, sub});
    expect(b.classes().firstWhere((c) => c.id == sub).parentIds, [root]);
    expect(b.classes().firstWhere((c) => c.id == sub).leadMinutes, [10080, 0]);

    // Importing again changes nothing: the copy is not newer.
    final again = await MarkdownMirror.importFrom(dir, b);
    expect(again.notes, 0);
    expect(again.skipped, 1);
  }, skip: skip);

  test('type, status, fields, archive flag and typed links survive an export and import', () async {
    final a = Repository(AppDatabase.openInMemory());
    final c = a.createClass('Дела', const []);
    a.setClassDefaultKind(c, 'task');
    final t1 = a.saveNote(
      id: 't1', title: 'Сдать отчёт', body: '', primaryClassId: c, kind: 'task',
      status: 'done', fields: {'priority': 'высокая'}, archived: true, doneAt: DateTime(2026, 12, 1, 12),
    );
    final t2 = a.saveNote(id: 't2', title: 'Проект', body: '', primaryClassId: c, kind: 'project');
    a.addLink(t1, t2, kind: 'part');

    final dir = await Directory.systemTemp.createTemp('sb_mirror2');
    addTearDown(() => dir.delete(recursive: true));
    await MarkdownMirror.exportTo(dir, a);

    final b = Repository(AppDatabase.openInMemory());
    final r = await MarkdownMirror.importFrom(dir, b);
    expect(r.errors, isEmpty);
    final n = b.allNotes(includeArchived: true).firstWhere((x) => x.id == 't1');
    expect(n.kind, 'task');
    expect(n.status, 'done');
    expect(n.fields['priority'], 'высокая');
    expect(n.archived, isTrue);
    expect(n.doneAt, DateTime(2026, 12, 1, 12));
    expect(b.classes().single.defaultKind, 'task');
    expect(b.linksOf('t1').single.kind, 'part');
  }, skip: skip);

  test('calendar import adds events once', () {
    final repo = Repository(AppDatabase.openInMemory())..seedIfEmpty();
    const ics = '''BEGIN:VCALENDAR
BEGIN:VEVENT
UID:a-1
SUMMARY:Каждый год
DTSTART;VALUE=DATE:20270312
RRULE:FREQ=YEARLY
END:VEVENT
BEGIN:VEVENT
UID:a-2
SUMMARY:Давно прошло
DTSTART:20150101T100000
END:VEVENT
END:VCALENDAR
''';
    final first = IcsImport.run(repo, ics);
    expect(first.imported, 1);
    expect(first.skipped, 1);
    final note = repo.allNotes().single;
    expect(note.repeat, 'yearly');
    expect(repo.classes().firstWhere((c) => c.id == note.primaryClassId).name, 'События');

    final second = IcsImport.run(repo, ics);
    expect(second.imported, 0);
    expect(repo.allNotes(), hasLength(1));
  }, skip: skip);
}
