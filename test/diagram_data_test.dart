import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/data/models.dart';
import 'package:nexus/domain/diagram_data.dart';

Note note(String id, String kind, {String status = 'open', DateTime? at, Map<String, Object?> fields = const {}}) => Note(
      id: id,
      title: id,
      body: '',
      createdAt: DateTime(2026, 12, 10),
      updatedAt: DateTime(2026, 12, 10),
      classIds: const ['c'],
      primaryClassId: 'c',
      kind: kind,
      status: status,
      eventAt: at,
      fields: fields,
    );

void main() {
  // Tuesday, 15 December 2026
  final now = DateTime(2026, 12, 15, 10);

  test('tasks give a status donut with the biggest slice first', () {
    final specs = DiagramBuilder.build(
      [note('a', 'task'), note('b', 'task', status: 'done'), note('c', 'task', status: 'done')],
      const {},
      now,
    );
    final donut = specs.whereType<DonutSpec>().firstWhere((s) => s.title == 'Статусы');
    expect(donut.slices.first.label, 'Выполнено');
    expect(donut.slices.first.value, 2);
  });

  test('completions are counted per week', () {
    final specs = DiagramBuilder.build(
      [note('a', 'task', status: 'done')],
      {'a': [DateTime(2026, 12, 14), DateTime(2026, 12, 8)]},
      now,
    );
    final bars = specs.whereType<BarsSpec>().firstWhere((s) => s.title == 'Сделано по неделям');
    expect(bars.bars.last.value, 1);
    expect(bars.bars[10].value, 1);
  });

  test('expenses are summed by month and by category', () {
    final specs = DiagramBuilder.build(
      [
        note('a', 'expense', at: DateTime(2026, 12, 3), fields: {'amount': 100, 'category': 'еда'}),
        note('b', 'expense', at: DateTime(2026, 12, 9), fields: {'amount': '200', 'category': 'еда'}),
        note('c', 'expense', at: DateTime(2026, 12, 9), fields: {'amount': 50, 'direction': 'доход'}),
      ],
      const {},
      now,
    );
    final bars = specs.whereType<BarsSpec>().firstWhere((s) => s.title == 'Расходы по месяцам');
    expect(bars.bars.last.value, 300);
    final donut = specs.whereType<DonutSpec>().firstWhere((s) => s.title.startsWith('Расходы за месяц'));
    expect(donut.slices.single.label, 'еда');
  });

  test('a health metric becomes a line', () {
    final specs = DiagramBuilder.build(
      [
        note('a', 'health', at: DateTime(2026, 12, 1), fields: {'metric': 'вес', 'value': 70}),
        note('b', 'health', at: DateTime(2026, 12, 8), fields: {'metric': 'вес', 'value': 69.5}),
      ],
      const {},
      now,
    );
    final line = specs.whereType<LineSpec>().single;
    expect(line.title, 'вес');
    expect(line.points.length, 2);
  });

  test('streak counts days in a row and forgives a day not done yet', () {
    final today = DateTime(2026, 12, 15);
    expect(DiagramBuilder.currentStreak([DateTime(2026, 12, 13), DateTime(2026, 12, 14), today], today), 3);
    expect(DiagramBuilder.currentStreak([DateTime(2026, 12, 13), DateTime(2026, 12, 14)], today), 2);
    expect(DiagramBuilder.currentStreak([DateTime(2026, 12, 10)], today), 0);
  });

  test('an empty class has no diagrams', () {
    expect(DiagramBuilder.build(const [], const {}, now), isEmpty);
  });
}
