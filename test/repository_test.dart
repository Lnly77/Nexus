import 'dart:io';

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
  final skip = _sqliteAvailable()
      ? null
      : 'native sqlite3 library not found (CI installs libsqlite3)';
  void t(String name, dynamic Function() body) => test(name, body, skip: skip);

  late Repository repo;
  setUp(() {
    if (skip == null) repo = Repository(AppDatabase.openInMemory());
  });

  group('class graph', () {
    t(
      'clearing notes and classes stays empty after seeding is checked again',
      () {
        repo.seedIfEmpty();
        final classId = repo.classes().first.id;
        repo.saveNote(title: 'Удалить', body: '', primaryClassId: classId);

        repo.clearAllNotesAndClasses();

        expect(repo.allNotes(includeArchived: true), isEmpty);
        expect(repo.search('удалить'), isEmpty);
        expect(repo.classes(), isEmpty);
        repo.seedIfEmpty();
        expect(repo.classes(), isEmpty);
      },
    );

    t('a class cannot become a child of its own descendant', () {
      final a = repo.createClass('A', const []);
      final b = repo.createClass('B', [a]);
      expect(() => repo.setParents(a, [b]), throwsArgumentError);
    });

    t('deleting a class lifts its subclasses and moves its notes up', () {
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

    t('a note of a deleted root class stays, without a class', () {
      final a = repo.createClass('A', const []);
      repo.saveNote(title: 'n', body: '', primaryClassId: a);
      repo.deleteClass(a);
      final n = repo.allNotes().single;
      expect(n.primaryClassId, isNull);
      expect(n.classIds, isEmpty);
    });

    t('renaming a class updates search by class name', () {
      final a = repo.createClass('Старое', const []);
      repo.saveNote(title: 'заметка', body: '', primaryClassId: a);
      repo.renameClass(a, 'Новое');
      expect(repo.search('новое'), hasLength(1));
      expect(repo.search('старое'), isEmpty);
    });

    t('protection is inherited from any ancestor', () {
      final a = repo.createClass('A', const []);
      final b = repo.createClass('B', [a]);
      expect(repo.requiresEncryption([b]), isFalse);
      repo.setClassEncrypted(a, true);
      expect(repo.requiresEncryption([b]), isTrue);
    });
  });

  group('search', () {
    t(
      'stores local semantic vectors and removes vectors for protected notes',
      () {
        final openClass = repo.createClass('Общее', const []);
        final protectedClass = repo.createClass(
          'Секреты',
          const [],
          encrypted: true,
        );
        final openId = repo.saveNote(
          title: 'Открытая заметка',
          body: '',
          primaryClassId: openClass,
        );
        final secretId = repo.saveNote(
          title: 'Секретная заметка',
          body: '',
          primaryClassId: protectedClass,
        );
        final updated = repo.allNotes().firstWhere((note) => note.id == openId);
        repo.saveSemanticVector(openId, 'model-v1', updated.updatedAt, [
          .25,
          .75,
        ]);
        repo.saveSemanticVector(secretId, 'model-v1', updated.updatedAt, [
          .5,
          .5,
        ]);

        expect(repo.semanticVectors('model-v1')[openId]?.$2, [.25, .75]);
        expect(repo.unprotectedNotes().map((note) => note.id), [openId]);
        expect(repo.semanticVectors('model-v1').keys, [openId]);
      },
    );

    t('ranks title matches ahead of body-only matches', () {
      final classId = repo.createClass('Общее', const []);
      repo.saveNote(
        title: 'Черновик',
        body: 'проектные заметки',
        primaryClassId: classId,
      );
      repo.saveNote(title: 'Проект Альфа', body: '', primaryClassId: classId);

      expect(repo.search('проект').first.title, 'Проект Альфа');
    });

    t('returns the shortest path to a linked search result', () {
      final classId = repo.createClass('Общее', const []);
      final start = repo.saveNote(
        title: 'Старт',
        body: '',
        primaryClassId: classId,
      );
      final middle = repo.saveNote(
        title: 'Связь',
        body: '',
        primaryClassId: classId,
      );
      final target = repo.saveNote(
        title: 'Найденное',
        body: '',
        primaryClassId: classId,
      );
      final unrelated = repo.saveNote(
        title: 'Не связано',
        body: '',
        primaryClassId: classId,
      );
      repo.addLink(start, middle);
      repo.addLink(middle, target);

      expect(repo.linkPathToAny(start, [unrelated, target]).map((n) => n.id), [
        start,
        middle,
        target,
      ]);
      expect(repo.linkPathToAny(start, [unrelated]), isEmpty);
    });

    t('finds by another form of the word, by an alias and by a typo', () {
      final a = repo.createClass('Доступы', const []);
      repo.saveNote(
        title: 'Код домофона',
        body: 'в общежитии',
        primaryClassId: a,
        keywords: 'подъезд вход',
      );
      expect(repo.search('домофону'), hasLength(1));
      expect(repo.search('подъезд'), hasLength(1));
      expect(repo.search('домафон'), hasLength(1));
      expect(repo.search('самолёт'), isEmpty);
    });

    t('bodies of protected classes are not indexed', () {
      final a = repo.createClass('Секреты', const [], encrypted: true);
      repo.saveNote(title: 'пароль', body: 'тайноеслово', primaryClassId: a);
      expect(repo.search('тайноеслово'), isEmpty);
      expect(repo.search('пароль'), hasLength(1));
    });
  });

  group('search history', () {
    t('deduplicates history, toggles saved queries, and deletes entries', () {
      repo.recordSearch('  домофон  ');
      repo.recordSearch('домофон');
      expect(repo.searchRecords(saved: false), hasLength(1));

      expect(repo.toggleSavedSearch('домофон'), isTrue);
      expect(repo.isSearchSaved('домофон'), isTrue);
      expect(repo.searchRecords(saved: true).single.query, 'домофон');
      expect(repo.searchRecords(saved: false), isEmpty);

      repo.recordSearch('домофон');
      expect(repo.searchRecords(saved: true), hasLength(1));
      expect(repo.toggleSavedSearch('домофон'), isFalse);
      expect(repo.searchRecords(saved: false), hasLength(1));

      repo.deleteSearchRecord('домофон');
      expect(repo.searchRecords(saved: false), isEmpty);
      expect(repo.searchRecords(saved: true), isEmpty);
    });

    t('keeps bounded recent history without pruning saved searches', () {
      repo.toggleSavedSearch('важный запрос');
      for (var i = 0; i < 35; i++) {
        repo.recordSearch('запрос $i');
      }

      expect(repo.searchRecords(saved: false), hasLength(30));
      expect(repo.searchRecords(saved: true).single.query, 'важный запрос');
    });
  });

  group('reminders and batches', () {
    t('lead times: own, then class, then the default', () {
      final a = repo.createClass('A', const []);
      final id = repo.saveNote(
        title: 'n',
        body: '',
        primaryClassId: a,
        eventAt: DateTime(2027, 1, 1),
      );
      expect(repo.effectiveLeadMinutes(repo.allNotes().single), const [
        1440,
        0,
      ]);
      repo.setClassLeadMinutes(a, [10080, 0]);
      expect(repo.effectiveLeadMinutes(repo.allNotes().single), const [
        10080,
        0,
      ]);
      repo.saveNote(
        id: id,
        title: 'n',
        body: '',
        primaryClassId: a,
        eventAt: DateTime(2027, 1, 1),
        leadMinutes: [60],
      );
      expect(repo.effectiveLeadMinutes(repo.allNotes().single), const [60]);
    });

    t('a batch of saves joins one transaction', () {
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
    t('completing a repeating note moves it to the next occurrence', () {
      final a = repo.createClass('A', const []);
      final id = repo.saveNote(
        title: 'ДР',
        body: '',
        primaryClassId: a,
        eventAt: DateTime(2026, 3, 12, 9),
        repeat: 'yearly',
        kind: 'event',
      );
      repo.completeNote(id, now: DateTime(2026, 12, 1));
      final n = repo.allNotes().single;
      expect(n.eventAt, DateTime(2027, 3, 12, 9));
      expect(n.status, 'open');
      expect(repo.completionTimes([id])[id], hasLength(1));
    });

    t(
      'a plain task becomes done, then archived after a week, and can come back',
      () {
        final a = repo.createClass('A', const []);
        final id = repo.saveNote(
          title: 'сдать',
          body: '',
          primaryClassId: a,
          kind: 'task',
        );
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
      },
    );

    t('archived notes are not found by search', () {
      final a = repo.createClass('A', const []);
      final id = repo.saveNote(
        title: 'секретный план',
        body: '',
        primaryClassId: a,
      );
      repo.setArchived(id, true);
      expect(repo.search('секретный'), isEmpty);
    });

    t('a save that does not mention the type keeps type and fields', () {
      final a = repo.createClass('A', const []);
      final id = repo.saveNote(
        title: 'обед',
        body: '',
        primaryClassId: a,
        kind: 'expense',
        fields: {'amount': 5},
      );
      repo.saveNote(id: id, title: 'обед в кафе', body: '', primaryClassId: a);
      final n = repo.allNotes().single;
      expect(n.kind, 'expense');
      expect(n.fields['amount'], 5);
    });

    t('[[Title]] makes a link and a backlink', () {
      final a = repo.createClass('A', const []);
      final x = repo.saveNote(title: 'Алгоритмы', body: '', primaryClassId: a);
      final y = repo.saveNote(
        title: 'План',
        body: 'см. [[алгоритмы]]',
        primaryClassId: a,
      );
      final out = repo.linksOf(y).single;
      expect(out.other.id, x);
      expect(out.outgoing, isTrue);
      final back = repo.linksOf(x).single;
      expect(back.other.id, y);
      expect(back.outgoing, isFalse);
    });

    t('the inbox class is created once', () {
      expect(repo.inboxClassId(), repo.inboxClassId());
    });
  });

  group('cheap queries', () {
    t('primaryCounts counts main classes only', () {
      final a = repo.createClass('A', const []);
      final b = repo.createClass('B', const []);
      repo.saveNote(
        title: '1',
        body: '',
        primaryClassId: a,
        extraClassIds: [b],
      );
      repo.saveNote(title: '2', body: '', primaryClassId: a);
      expect(repo.primaryCounts(), {a: 2});
    });

    t('datedNotes returns dated, not archived notes in date order', () {
      final a = repo.createClass('A', const []);
      repo.saveNote(
        title: 'late',
        body: '',
        primaryClassId: a,
        eventAt: DateTime(2027, 5, 1),
      );
      repo.saveNote(title: 'plain', body: '', primaryClassId: a);
      final soon = repo.saveNote(
        title: 'soon',
        body: '',
        primaryClassId: a,
        eventAt: DateTime(2027, 1, 1),
      );
      final gone = repo.saveNote(
        title: 'gone',
        body: '',
        primaryClassId: a,
        eventAt: DateTime(2026, 12, 1),
      );
      repo.setArchived(gone, true);
      expect(repo.datedNotes().first.id, soon);
      expect(repo.datedNotes().map((n) => n.title), ['soon', 'late']);
    });
  });

  group('smart search', () {
    late String home;
    setUp(() {
      home = repo.createClass('Дом', const []);
    });

    t('type and week narrow the list', () {
      final now = DateTime(2026, 12, 15, 10);
      repo.saveNote(
        title: 'Позвонить маме',
        body: '',
        primaryClassId: home,
        kind: 'task',
        eventAt: DateTime(2026, 12, 16, 9),
      );
      repo.saveNote(
        title: 'Сдать отчёт',
        body: '',
        primaryClassId: home,
        kind: 'task',
        eventAt: DateTime(2027, 1, 20, 9),
      );
      repo.saveNote(
        title: 'Идея про дом',
        body: '',
        primaryClassId: home,
        kind: 'idea',
      );
      final r = repo.smartSearch('задачи на этой неделе', now: now);
      expect(r.notes.map((n) => n.title), ['Позвонить маме']);
      expect(r.explain, isNotEmpty);
    });

    t('overdue finds unfinished tasks before today only', () {
      final now = DateTime(2026, 12, 15, 10);
      repo.saveNote(
        title: 'Старое',
        body: '',
        primaryClassId: home,
        kind: 'task',
        eventAt: DateTime(2026, 12, 1, 9),
      );
      final done = repo.saveNote(
        title: 'Старое сделанное',
        body: '',
        primaryClassId: home,
        kind: 'task',
        eventAt: DateTime(2026, 12, 2, 9),
      );
      repo.setStatus(done, 'done');
      repo.saveNote(
        title: 'Будущее',
        body: '',
        primaryClassId: home,
        kind: 'task',
        eventAt: DateTime(2026, 12, 30, 9),
      );
      expect(
        repo.smartSearch('просроченные', now: now).notes.map((n) => n.title),
        ['Старое'],
      );
    });

    t('a yearly birthday is found for the month it falls in', () {
      repo.saveNote(
        title: 'День рождения мамы',
        body: '',
        primaryClassId: home,
        kind: 'event',
        eventAt: DateTime(1970, 3, 12, 9),
        repeat: 'yearly',
      );
      expect(repo.smartSearch('дни рождения в марте').notes, hasLength(1));
      expect(repo.smartSearch('дни рождения в июне').notes, isEmpty);
    });

    t('class and status operators', () {
      final work = repo.createClass('Работа', const []);
      repo.saveNote(
        title: 'Отчёт',
        body: '',
        primaryClassId: work,
        kind: 'task',
      );
      repo.saveNote(
        title: 'Отчёт дома',
        body: '',
        primaryClassId: home,
        kind: 'task',
      );
      expect(
        repo
            .smartSearch('класс:Работа статус:открыто')
            .notes
            .map((n) => n.title),
        ['Отчёт'],
      );
    });

    t('a word that only looks like a type falls back to plain text', () {
      repo.saveNote(
        title: 'Задача про лето',
        body: '',
        primaryClassId: home,
        kind: 'note',
      );
      expect(repo.smartSearch('задача лето').notes, hasLength(1));
    });
  });

  group('batch operations', () {
    t(
      'status, class and archive for several notes; protected notes are skipped',
      () {
        final a = repo.createClass('A', const []);
        final b = repo.createClass('B', const []);
        final secret = repo.createClass('S', const [], encrypted: true);
        final n1 = repo.saveNote(
          title: '1',
          body: '',
          primaryClassId: a,
          kind: 'task',
        );
        final n2 = repo.saveNote(
          title: '2',
          body: '',
          primaryClassId: a,
          kind: 'task',
        );
        final n3 = repo.saveNote(title: '3', body: '', primaryClassId: secret);

        expect(repo.changeNotes([n1, n2, n3], primaryClassId: b), 1);
        expect(repo.noteById(n1)!.primaryClassId, b);
        expect(repo.noteById(n3)!.primaryClassId, secret);

        repo.changeNotes([n1, n2], status: 'done');
        expect(repo.noteById(n2)!.status, 'done');
        repo.changeNotes([n1], archived: true);
        expect(repo.allNotes().map((n) => n.id), isNot(contains(n1)));

        repo.deleteNotes([n2]);
        expect(repo.noteById(n2), isNull);
        // moving into a protected class is refused for every note
        expect(repo.changeNotes([n1], primaryClassId: secret), 1);
      },
    );

    t('an in-memory database has no snapshot', () {
      expect(repo.snapshot('x'), isNull);
    });

    t('a file snapshot can be reopened with its notes intact', () {
      final directory = Directory.systemTemp.createTempSync('nexus-snapshot-');
      final database = AppDatabase.openFile('${directory.path}\\nexus.db');
      try {
        final fileRepo = Repository(database);
        final classId = fileRepo.createClass('Заметки', const []);
        final id = fileRepo.saveNote(
          title: 'Снимок',
          body: 'Сохранено',
          primaryClassId: classId,
        );
        final snapshotPath = fileRepo.snapshot('before-import');
        expect(snapshotPath, isNotNull);

        final snapshot = AppDatabase.openFile(snapshotPath!);
        try {
          expect(Repository(snapshot).noteById(id)?.body, 'Сохранено');
        } finally {
          snapshot.close();
        }
      } finally {
        database.close();
        directory.deleteSync(recursive: true);
      }
    });
  });
}
