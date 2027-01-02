import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/data/models.dart';
import 'package:nexus/domain/smart_add.dart';

NoteClass cls(String id, String name) => NoteClass(
  id: id,
  name: name,
  color: 0,
  encrypted: false,
  parentIds: const [],
);

Note note(String id, String title, String classId, {String kind = 'note'}) =>
    Note(
      id: id,
      title: title,
      body: '',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      classIds: [classId],
      primaryClassId: classId,
      kind: kind,
    );

void main() {
  final now = DateTime(2026, 12, 15, 10);
  final index = SmartIndex(
    [cls('st', 'Учёба'), cls('home', 'Дом')],
    [
      note('1', 'Конспект: алгоритмы', 'st'),
      note('2', 'Конспект: базы данных', 'st'),
      note('3', 'Купить хлеб', 'home', kind: 'task'),
    ],
  );

  test('a task with a date', () {
    final s = SmartAdd.analyze('Позвонить маме завтра в 9', index, now);
    expect(s.kindId, 'task');
    expect(s.eventAt, DateTime(2026, 12, 16, 9));
    expect(s.title, 'Позвонить маме');
  });

  test('a birthday repeats every year', () {
    final s = SmartAdd.analyze('день рождения Марека 12 марта', index, now);
    expect(s.kindId, 'event');
    expect(s.repeat, 'yearly');
    expect(s.eventAt, DateTime(2027, 3, 12, 9));
    expect(s.title, 'День рождения Марека');
  });

  test(
    'money means an expense, a link means a link, a question mark a question',
    () {
      expect(
        SmartAdd.analyze('купил хлеб за 120 руб', index, now).kindId,
        'expense',
      );
      expect(
        SmartAdd.analyze('https://example.com/page', index, now).kindId,
        'link',
      );
      expect(
        SmartAdd.analyze('как работает индекс?', index, now).kindId,
        'question',
      );
    },
  );

  test('the class comes from the words of existing notes', () {
    final s = SmartAdd.analyze('конспект по базам данных', index, now);
    expect(s.bestClass?.classId, 'st');
  });

  test('learns a corrected note kind from saved notes in a matching class', () {
    final personal = cls('personal', 'Личное');
    final learnedIndex = SmartIndex(
      [personal],
      [
        note('1', 'Личное письмо семье', 'personal', kind: 'task'),
        note('2', 'Личное письмо друзьям', 'personal', kind: 'task'),
      ],
    );

    final suggestion = SmartAdd.analyze(
      'Личное письмо коллегам',
      learnedIndex,
      now,
    );

    expect(suggestion.bestClass?.classId, 'personal');
    expect(suggestion.kindId, 'task');
  });

  test('#tag chooses the class and is removed from the title', () {
    final s = SmartAdd.analyze('#дом купить молоко', index, now);
    expect(s.bestClass?.classId, 'home');
    expect(s.title, 'Купить молоко');
  });

  test('a text with nothing to go on stays a plain note', () {
    final s = SmartAdd.analyze('просто мысль без примет', index, now);
    expect(s.kindId, 'note');
    expect(s.eventAt, isNull);
  });

  test('extracts a person, a place, and links without losing link kind', () {
    final suggestion = SmartAdd.analyze(
      'Встреча с @Марек место: офис https://example.com/agenda',
      index,
      now,
    );

    expect(suggestion.person, 'Марек');
    expect(suggestion.place, 'офис');
    expect(suggestion.links, ['https://example.com/agenda']);
    expect(suggestion.kindId, 'link');
    expect(
      SmartAdd.analyze('Встреча с @Марек место: офис', index, now).kindId,
      'meeting',
    );
  });

  test('suggests related notes and distinguishes an exact duplicate', () {
    final smartIndex = SmartIndex(
      [cls('work', 'Работа')],
      [
        note('related', 'Купить молоко и хлеб вечером после работы', 'work'),
        note('duplicate', 'Купить хлеб', 'work'),
      ],
    );

    final suggestion = SmartAdd.analyze('Купить хлеб', smartIndex, now);

    expect(suggestion.duplicateNotes.map((n) => n.id), ['duplicate']);
    expect(suggestion.relatedNotes.map((n) => n.id), isNotEmpty);
    expect(suggestion.relatedNotes.any((n) => n.id == 'duplicate'), isFalse);
  });

  test('offers a subclass when the matching parent has no fitting child', () {
    final parent = cls('work', 'Работа');
    final child = NoteClass(
      id: 'clients',
      name: 'Клиенты',
      color: 0,
      encrypted: false,
      parentIds: const ['work'],
    );
    final hierarchy = SmartIndex(
      [parent, child],
      [
        note('1', 'Рабочее планирование', 'work'),
        note('2', 'Клиенты обзор', 'clients'),
      ],
    );

    final suggestion = SmartAdd.analyze('#Работа планирование', hierarchy, now);

    expect(suggestion.subclassParentId, 'work');
  });

  test('offers a subclass under a matching class with no children', () {
    final parent = cls('work', 'Работа');
    final hierarchy = SmartIndex(
      [parent],
      [note('1', 'Рабочее планирование', 'work')],
    );

    final suggestion = SmartAdd.analyze('#Работа планирование', hierarchy, now);

    expect(suggestion.subclassParentId, 'work');
  });

  test('does not offer a subclass when an existing child fits', () {
    final parent = cls('work', 'Работа');
    final child = NoteClass(
      id: 'clients',
      name: 'Клиенты',
      color: 0,
      encrypted: false,
      parentIds: const ['work'],
    );
    final hierarchy = SmartIndex(
      [parent, child],
      [
        note('1', 'Рабочее планирование', 'work'),
        note('2', 'Клиенты обзор', 'clients'),
      ],
    );

    final suggestion = SmartAdd.analyze('#Клиенты контакт', hierarchy, now);

    expect(suggestion.bestClass?.classId, 'clients');
    expect(suggestion.subclassParentId, isNull);
  });
}
