import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/data/database.dart';
import 'package:nexus/data/repository.dart';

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

  late Repository repo;
  setUp(() {
    if (skip == null) repo = Repository(AppDatabase.openInMemory());
  });

  group('class graph', () {
    test('a class cannot become a child of its own descendant', () {
      final a = repo.createClass('A', const []);
      final b = repo.createClass('B', [a]);
      expect(() => repo.setParents(a, [b]), throwsArgumentError);
    });

    test('deleting a class lifts its subclasses and moves its notes up', () {
      final a = repo.createClass('A', const []);
      final b = repo.createClass('B', [a]);
      final c = repo.createClass('C', [b]);
      final id = repo.saveNote(title: 'n', body: '', primaryClassId: c);

      repo.deleteClass(b);
      expect(repo.classes().firstWhere((x) => x.id == c).parentIds, [a]);

      repo.deleteClass(c);
      final n = repo.allNotes().single;
      expect(n.id, id);
      expect(n.primaryClassId, a);
    });

    test('a note of a deleted root class stays, without a class', () {
      final a = repo.createClass('A', const []);
      repo.saveNote(title: 'n', body: '', primaryClassId: a);
      repo.deleteClass(a);
      final n = repo.allNotes().single;
      expect(n.primaryClassId, isNull);
      expect(n.classIds, isEmpty);
    });

    test('renaming a class updates search by class name', () {
      final a = repo.createClass('Старое', const []);
      repo.saveNote(title: 'заметка', body: '', primaryClassId: a);
      repo.renameClass(a, 'Новое');
      expect(repo.search('новое'), hasLength(1));
      expect(repo.search('старое'), isEmpty);
    });

    test('protection is inherited from any ancestor', () {
      final a = repo.createClass('A', const []);
      final b = repo.createClass('B', [a]);
      expect(repo.requiresEncryption([b]), isFalse);
      repo.setClassEncrypted(a, true);
      expect(repo.requiresEncryption([b]), isTrue);
    });
  });

  group('search', () {
    test('finds by another form of the word, by an alias and by a typo', () {
      final a = repo.createClass('Доступы', const []);
      repo.saveNote(title: 'Код домофона', body: 'в общежитии', primaryClassId: a, keywords: 'подъезд вход');
      expect(repo.search('домофону'), hasLength(1));
      expect(repo.search('подъезд'), hasLength(1));
      expect(repo.search('домафон'), hasLength(1));
      expect(repo.search('самолёт'), isEmpty);
    });

    test('bodies of protected classes are not indexed', () {
      final a = repo.createClass('Секреты', const [], encrypted: true);
      repo.saveNote(title: 'пароль', body: 'тайноеслово', primaryClassId: a);
      expect(repo.search('тайноеслово'), isEmpty);
      expect(repo.search('пароль'), hasLength(1));
    });
  });

  group('reminders and batches', () {
    test('lead times: own, then class, then the default', () {
      final a = repo.createClass('A', const []);
      final id = repo.saveNote(title: 'n', body: '', primaryClassId: a, eventAt: DateTime(2027, 1, 1));
      expect(repo.effectiveLeadMinutes(repo.allNotes().single), const [1440, 0]);
      repo.setClassLeadMinutes(a, [10080, 0]);
      expect(repo.effectiveLeadMinutes(repo.allNotes().single), const [10080, 0]);
      repo.saveNote(id: id, title: 'n', body: '', primaryClassId: a, eventAt: DateTime(2027, 1, 1), leadMinutes: [60]);
      expect(repo.effectiveLeadMinutes(repo.allNotes().single), const [60]);
    });

    test('a batch of saves joins one transaction', () {
      final a = repo.createClass('A', const []);
      repo.transaction(() {
        for (var i = 0; i < 50; i++) {
          repo.saveNote(title: 'n$i', body: '', primaryClassId: a);
        }
      });
      expect(repo.allNotes(), hasLength(50));
    });
  });

  group('task lifecycle, links and types', () {
    test('completing a repeating note moves it to the next occurrence', () {
      final a = repo.createClass('A', const []);
      final id = repo.saveNote(
          title: 'ДР', body: '', primaryClassId: a, eventAt: DateTime(2026, 3, 12, 9), repeat: 'yearly', kind: 'event');
      repo.completeNote(id, now: DateTime(2026, 12, 1));
      final n = repo.allNotes().single;
      expect(n.eventAt, DateTime(2027, 3, 12, 9));
      expect(n.status, 'open');
      expect(repo.completionTimes([id])[id], hasLength(1));
    });

    test('a plain task becomes done, then archived after a week, and can come back', () {
      final a = repo.createClass('A', const []);
      final id = repo.saveNote(title: 'сдать', body: '', primaryClassId: a, kind: 'task');
      repo.completeNote(id, now: DateTime(2026, 12, 1));
      final n = repo.allNotes().single;
      expect(n.status, 'done');
      expect(n.doneAt, DateTime(2026, 12, 1));
      expect(repo.archiveFinished(now: DateTime(2026, 12, 5)), 0);
      expect(repo.archiveFinished(now: DateTime(2026, 12, 9)), 1);
      expect(repo.allNotes(), isEmpty);
      expect(repo.archivedNotes(), hasLength(1));
      repo.reopenNote(id);
      expect(repo.allNotes().single.status, 'open');
    });

    test('archived notes are not found by search', () {
      final a = repo.createClass('A', const []);
      final id = repo.saveNote(title: 'секретный план', body: '', primaryClassId: a);
      repo.setArchived(id, true);
      expect(repo.search('секретный'), isEmpty);
    });

    test('a save that does not mention the type keeps type and fields', () {
      final a = repo.createClass('A', const []);
      final id = repo.saveNote(title: 'обед', body: '', primaryClassId: a, kind: 'expense', fields: {'amount': 5});
      repo.saveNote(id: id, title: 'обед в кафе', body: '', primaryClassId: a);
      final n = repo.allNotes().single;
      expect(n.kind, 'expense');
      expect(n.fields['amount'], 5);
    });

    test('[[Title]] makes a link and a backlink', () {
      final a = repo.createClass('A', const []);
      final x = repo.saveNote(title: 'Алгоритмы', body: '', primaryClassId: a);
      final y = repo.saveNote(title: 'План', body: 'см. [[алгоритмы]]', primaryClassId: a);
      final out = repo.linksOf(y).single;
      expect(out.other.id, x);
      expect(out.outgoing, isTrue);
      final back = repo.linksOf(x).single;
      expect(back.other.id, y);
      expect(back.outgoing, isFalse);
    });

    test('the inbox class is created once', () {
      expect(repo.inboxClassId(), repo.inboxClassId());
    });
  });
}
