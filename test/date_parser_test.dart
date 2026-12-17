import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/domain/date_parser.dart';

void main() {
  // Tuesday, 15 December 2026, 10:00
  final now = DateTime(2026, 12, 15, 10);

  test('tomorrow at 9', () {
    final p = DateParser.parse('позвонить маме завтра в 9', now);
    expect(p.at, DateTime(2026, 12, 16, 9));
    expect(p.timeGiven, isTrue);
    expect(p.rest, 'позвонить маме');
  });

  test('a weekday and a time', () {
    final p = DateParser.parse('в пятницу в 18:30 встреча с командой', now);
    expect(p.at, DateTime(2026, 12, 18, 18, 30));
    expect(p.rest, 'встреча с командой');
  });

  test('a date without a year means the next one', () {
    final p = DateParser.parse('12 марта день рождения', now);
    expect(p.at, DateTime(2027, 3, 12, 9));
    expect(p.timeGiven, isFalse);
    expect(p.rest, 'день рождения');
  });

  test('in N weeks', () {
    final p = DateParser.parse('через 2 недели сдать отчёт', now);
    expect(p.at, DateTime(2026, 12, 29, 9));
    expect(p.rest, 'сдать отчёт');
  });

  test('in an hour is the moment itself', () {
    final p = DateParser.parse('через час выйти', now);
    expect(p.at, DateTime(2026, 12, 15, 11));
    expect(p.timeGiven, isTrue);
  });

  test('every year on a date', () {
    final p = DateParser.parse('каждый год 12 марта', now);
    expect(p.repeat, 'yearly');
    expect(p.at, DateTime(2027, 3, 12, 9));
  });

  test('every day without a time starts tomorrow morning', () {
    final p = DateParser.parse('каждый день пить воду', now);
    expect(p.repeat, 'daily');
    expect(p.at, DateTime(2026, 12, 16, 9));
    expect(p.rest, 'пить воду');
  });

  test('evening, and a time that has passed today moves to tomorrow', () {
    expect(DateParser.parse('в 8 вечера ужин', now).at, DateTime(2026, 12, 15, 20));
    expect(DateParser.parse('в 9 зарядка', now).at, DateTime(2026, 12, 16, 9));
  });

  test('today without a time means this evening', () {
    expect(DateParser.parse('сегодня позвонить', now).at, DateTime(2026, 12, 15, 18));
  });

  test('a weight is not a date', () {
    expect(DateParser.parse('купить 3.5 кг яблок', now).at, isNull);
  });
}
