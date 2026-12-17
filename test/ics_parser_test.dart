import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/domain/ics_parser.dart';

const sample = '''BEGIN:VCALENDAR
BEGIN:VEVENT
UID:bday-1
SUMMARY:День рождения мамы
DTSTART;VALUE=DATE:20270312
RRULE:FREQ=YEARLY
END:VEVENT
BEGIN:VEVENT
UID:meet-2
SUMMARY:Привет\\, мир
DESCRIPTION:Первая строка\\nвторая
DTSTART:20261205T080000Z
END:VEVENT
BEGIN:VEVENT
UID:long-3
SUMMARY:Очень длинное
  название
DTSTART:20261210T100000
RRULE:FREQ=WEEKLY;INTERVAL=2
END:VEVENT
BEGIN:VEVENT
UID:gone-4
SUMMARY:Отменено
STATUS:CANCELLED
DTSTART:20261211T100000
END:VEVENT
END:VCALENDAR
''';

void main() {
  final events = IcsParser.parse(sample);

  test('cancelled events are skipped', () {
    expect(events.map((e) => e.uid), ['bday-1', 'meet-2', 'long-3']);
  });

  test('an all-day yearly event becomes 09:00 and repeats every year', () {
    final e = events[0];
    expect(e.allDay, isTrue);
    expect(e.start, DateTime(2027, 3, 12, 9));
    expect(e.repeat, 'yearly');
    expect(e.approximate, isFalse);
  });

  test('UTC times become local, escapes are removed', () {
    final e = events[1];
    expect(e.start, DateTime.utc(2026, 12, 5, 8).toLocal());
    expect(e.title, 'Привет, мир');
    expect(e.description, 'Первая строка\nвторая');
  });

  test('folded lines are joined, every-2-weeks is marked as simplified', () {
    final e = events[2];
    expect(e.title, 'Очень длинное название');
    expect(e.repeat, 'weekly');
    expect(e.approximate, isTrue);
  });
}
