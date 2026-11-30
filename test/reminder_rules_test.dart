import 'package:flutter_test/flutter_test.dart';
import 'package:second_brain/domain/reminder_rules.dart';

void main() {
  test('yearly rule from Feb 29 clamps in non-leap years', () {
    final rule = ReminderRule(anchor: DateTime(2024, 2, 29, 9), repeat: Repeat.yearly);
    expect(rule.occurrence(1), DateTime(2025, 2, 28, 9));
    expect(rule.occurrence(4), DateTime(2028, 2, 29, 9));
  });

  test('monthly rule from Jan 31 clamps without drifting', () {
    final rule = ReminderRule(anchor: DateTime(2026, 1, 31, 8), repeat: Repeat.monthly);
    expect(rule.occurrence(1), DateTime(2026, 2, 28, 8));
    expect(rule.occurrence(2), DateTime(2026, 3, 31, 8));
  });

  test('next birthday after a date', () {
    final rule = ReminderRule(anchor: DateTime(2020, 3, 12, 9), repeat: Repeat.yearly);
    expect(rule.nextOccurrenceAfter(DateTime(2026, 11, 29)), DateTime(2027, 3, 12, 9));
  });

  test('a one-off event has no next occurrence after it passed', () {
    final rule = ReminderRule(anchor: DateTime(2026, 12, 5, 9));
    expect(rule.nextOccurrenceAfter(DateTime(2026, 12, 6)), isNull);
  });

  test('fire times with lead times skip the ones already in the past', () {
    final rule = ReminderRule(
      anchor: DateTime(2026, 12, 5, 9),
      leadTimes: const [Duration(days: 7), Duration(days: 1), Duration.zero],
    );
    final fires = rule.fireTimes(from: DateTime(2026, 11, 29, 12), until: DateTime(2026, 12, 31));
    expect(fires, [DateTime(2026, 12, 4, 9), DateTime(2026, 12, 5, 9)]);
  });
}
