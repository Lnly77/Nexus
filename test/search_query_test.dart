import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/domain/search_query.dart';

void main() {
  // Tuesday, 15 December 2026
  final now = DateTime(2026, 12, 15, 10);

  test('a plain phrase stays a plain search', () {
    final f = SearchQuery.parse('домофон общежитие', now);
    expect(f.isPlain, isTrue);
    expect(f.freeText, 'домофон общежитие');
  });

  test('"tasks this week": a type and the week', () {
    final f = SearchQuery.parse('задачи на этой неделе', now);
    expect(f.kinds, {'task'});
    expect(f.from, DateTime(2026, 12, 14));
    expect(f.to, DateTime(2026, 12, 21));
    expect(f.freeText, '');
    expect(f.explain, contains('Срок: на этой неделе'));
  });

  test('"what I wrote about the intercom last month"', () {
    final f =
        SearchQuery.parse('что я записал про домофон в прошлом месяце', now);
    expect(f.from, DateTime(2026, 11));
    expect(f.to, DateTime(2026, 12));
    expect(f.freeText, 'домофон');
    expect(f.kinds, isEmpty);
  });

  test('overdue and a type', () {
    final f = SearchQuery.parse('просроченные задачи', now);
    expect(f.overdue, isTrue);
    expect(f.kinds, {'task'});
  });

  test('not finished means open, in progress or waiting', () {
    final f = SearchQuery.parse('невыполненные задачи', now);
    expect(f.statuses, {'open', 'in_progress', 'waiting'});
  });

  test('a month name filters by the month of the year', () {
    final f = SearchQuery.parse('дни рождения в марте', now);
    expect(f.months, {3});
    expect(f.freeText, 'дни рождения');
  });

  test('operators', () {
    final f = SearchQuery.parse(
        'тип:задача класс:Дом статус:открыто домофон до:2026-12-31 после:2026-12-01',
        now);
    expect(f.kinds, {'task'});
    expect(f.classText, 'Дом');
    expect(f.statuses, contains('open'));
    expect(f.freeText, 'домофон');
    expect(f.from, DateTime(2026, 12, 1));
    expect(f.to, DateTime(2027, 1, 1));
  });

  test('quotes switch the parsing off', () {
    final f = SearchQuery.parse('"задачи на неделе"', now);
    expect(f.isPlain, isTrue);
    expect(f.freeText, 'задачи на неделе');
  });
}
