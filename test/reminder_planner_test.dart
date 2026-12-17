import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/data/models.dart';
import 'package:nexus/domain/reminder_planner.dart';

Note note(String id, DateTime at, {String repeat = 'none'}) => Note(
      id: id,
      title: 'Событие $id',
      body: '',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      classIds: const [],
      eventAt: at,
      repeat: repeat,
    );

void main() {
  final now = DateTime(2026, 11, 30);

  test('a yearly birthday gets a day-before and an at-the-time reminder', () {
    final plan = ReminderPlanner.plan(
      notes: [note('1', DateTime(2020, 3, 12, 9), repeat: 'yearly')],
      leadFor: (_) => const [1440, 0],
      now: now,
    );
    expect(plan.map((p) => p.at), [DateTime(2027, 3, 11, 9), DateTime(2027, 3, 12, 9)]);
    expect(plan.map((p) => p.body), ['Через 1 дн.', 'Сейчас']);
  });

  test('ids are stable between plans', () {
    final notes = [note('1', DateTime(2027, 1, 5, 9))];
    final a = ReminderPlanner.plan(notes: notes, leadFor: (_) => const [0], now: now);
    final b = ReminderPlanner.plan(notes: notes, leadFor: (_) => const [0], now: now);
    expect(a.single.id, b.single.id);
  });

  test('only the nearest notifications are kept (iOS holds 64)', () {
    final notes = [for (var i = 0; i < 100; i++) note('$i', DateTime(2026, 12, 1).add(Duration(days: i)))];
    final plan = ReminderPlanner.plan(notes: notes, leadFor: (_) => const [0], now: now, limit: 60);
    expect(plan.length, 60);
    expect(plan.first.at.isBefore(plan.last.at), isTrue);
  });

  test('notes without a date are ignored', () {
    final plain = Note(
      id: 'x', title: 't', body: '', createdAt: DateTime(2026), updatedAt: DateTime(2026), classIds: const [],
    );
    expect(ReminderPlanner.plan(notes: [plain], leadFor: (_) => const [0], now: now), isEmpty);
  });

  test('upcoming lists the next occurrence, soonest first', () {
    final list = ReminderPlanner.upcoming(
      [
        note('b', DateTime(2020, 3, 12, 9), repeat: 'yearly'),
        note('a', DateTime(2026, 12, 5, 9)),
        note('old', DateTime(2020, 1, 1, 9)),
      ],
      now,
      days: 120,
    );
    expect(list.map((e) => e.note.id), ['a', 'b']);
  });

  test('done and archived notes get no reminders', () {
    Note withStatus(String s, {bool archived = false}) => Note(
          id: s, title: s, body: '', createdAt: DateTime(2026), updatedAt: DateTime(2026), classIds: const [],
          eventAt: DateTime(2027, 1, 5, 9), status: s, archived: archived,
        );
    final plan = ReminderPlanner.plan(
      notes: [withStatus('done'), withStatus('cancelled'), withStatus('open', archived: true), withStatus('open')],
      leadFor: (_) => const [0],
      now: now,
    );
    expect(plan.map((p) => p.noteId), ['open']);
  });

  test('overdue lists unfinished tasks before today', () {
    final late = Note(
      id: 'late', title: 'late', body: '', createdAt: DateTime(2026), updatedAt: DateTime(2026), classIds: const [],
      kind: 'task', eventAt: DateTime(2026, 11, 20, 9),
    );
    final plainEvent = note('e', DateTime(2026, 11, 20, 9));
    expect(ReminderPlanner.overdue([late, plainEvent], now).map((e) => e.note.id), ['late']);
  });

  test('lead time labels', () {
    expect(ReminderPlanner.whenLabel(0), 'Сейчас');
    expect(ReminderPlanner.whenLabel(90), 'Через 1 ч');
    expect(ReminderPlanner.whenLabel(10080), 'Через 1 нед.');
    expect(ReminderPlanner.whenLabel(2880), 'Через 2 дн.');
  });
}
