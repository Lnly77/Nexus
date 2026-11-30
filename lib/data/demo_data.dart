import 'dart:math';

import 'repository.dart';

/// Fills an empty database with demo classes and notes (the same set as in
/// the web prototype). Safe to call repeatedly: existing classes are reused.
/// Demo data only: personal data must never be committed to the repository.
void seedDemoData(Repository repo) {
  final byName = {for (final c in repo.classes()) c.name: c.id};

  String cls(String name, [List<String> parents = const []]) {
    final existing = byName[name];
    if (existing != null) return existing;
    final id = repo.createClass(name, [for (final p in parents) byName[p]!]);
    byName[name] = id;
    return id;
  }

  final events = cls('События');
  final access = cls('Доступы');
  final knowledge = cls('Знания');
  final projects = cls('Проекты');
  final birthdays = cls('Дни рождения', ['События']);
  final intercoms = cls('Домофоны', ['Доступы']);
  final study = cls('Учёба', ['Знания']);
  final schedule = cls('Расписание', ['Учёба', 'События']);
  final github = cls('GitHub-проекты', ['Проекты']);
  final lectures = cls('Конспекты', ['Учёба']);

  void note(String title, String body, String primary,
      {List<String> extra = const [], String? date}) {
    repo.saveNote(
      title: title,
      body: body,
      primaryClassId: primary,
      extraClassIds: extra,
      eventAt: date == null ? null : DateTime.parse(date),
    );
  }

  note('День рождения мамы', 'Заказать цветы за неделю.', birthdays,
      date: '2027-03-12');
  note('День рождения друга', 'Купить подарок и забронировать столик.',
      birthdays,
      date: '2026-12-14');
  note('Код домофона (дом)', 'Демо-запись.', intercoms);
  note('Домофон в общежитии', 'Демо-запись.', intercoms);
  note('Пары: понедельник', 'Python, алгебра, польский.', schedule,
      extra: [events]);
  note('Пары: среда', 'Базы данных, алгоритмы.', schedule, extra: [events]);
  note('Конспект: базы данных', 'Нормальные формы, индексы, транзакции.',
      lectures);
  note('Конспект: алгоритмы', 'Сложность, сортировки, графы.', lectures);
  note('Список литературы', 'Книги к экзамену.', study);
  note('Second brain', 'Это приложение.', github);
  note('Парсер расписания', 'Скрипт на Python.', github);
  note('Идеи для сайта', 'Черновик структуры.', projects, extra: [github]);
  note('Дедлайн лабораторной', 'Сдать отчёт.', events, date: '2026-12-05');

  // Filler so the galaxy looks populated.
  final rnd = Random(7);
  const words = ['Идея', 'План', 'Заметка', 'Ссылка', 'Черновик', 'Итоги'];
  final pool = [
    events, access, knowledge, projects, birthdays, intercoms, study,
    schedule, github, lectures,
  ];
  final weights = [3, 2, 4, 2, 3, 2, 5, 2, 3, 4];
  final total = weights.reduce((a, b) => a + b);
  for (var i = 0; i < 270; i++) {
    var r = rnd.nextInt(total);
    var k = 0;
    while (r >= weights[k]) {
      r -= weights[k];
      k++;
    }
    note('${words[i % words.length]} ${i + 1}', 'Демо-заметка.', pool[k]);
  }
}

/// Adds [count] test notes in one transaction. A class that already has many
/// notes attracts more (like in real use: a few topics grow big), a few notes
/// also belong to a second class. Returns the number of notes added.
/// Test data only: remove it from the database before using the app for real.
int addTestNotes(Repository repo, {int count = 500}) {
  final classes = repo.classes();
  if (classes.isEmpty) return 0;
  final have = <String, int>{};
  for (final n in repo.allNotes()) {
    final id = n.primaryClassId;
    if (id != null) have[id] = (have[id] ?? 0) + 1;
  }
  final rnd = Random(DateTime.now().microsecondsSinceEpoch);
  const kinds = [
    'Идея', 'План', 'Ссылка', 'Контакт', 'Итоги', 'Вопрос', 'Памятка',
    'Черновик', 'Список', 'Задача',
  ];
  const topics = [
    'по учёбе', 'для проекта', 'на неделю', 'из лекции', 'про поездку',
    'по работе', 'для дома', 'на потом',
  ];
  final total0 = have.values.fold<int>(0, (a, b) => a + b);

  repo.transaction(() {
    for (var i = 0; i < count; i++) {
      final weights = [for (final c in classes) (have[c.id] ?? 0) + 3];
      var r = rnd.nextInt(weights.reduce((a, b) => a + b));
      var k = 0;
      while (r >= weights[k]) {
        r -= weights[k];
        k++;
      }
      final primary = classes[k].id;
      have[primary] = (have[primary] ?? 0) + 1;
      final extra = <String>[];
      if (rnd.nextDouble() < .05) {
        final other = classes[rnd.nextInt(classes.length)].id;
        if (other != primary) extra.add(other);
      }
      repo.saveNote(
        title: '${kinds[rnd.nextInt(kinds.length)]} '
            '${topics[rnd.nextInt(topics.length)]} ${total0 + i + 1}',
        body: 'Тестовая заметка.',
        primaryClassId: primary,
        extraClassIds: extra,
      );
    }
  });
  return count;
}
