import '../data/models.dart';
import 'note_kinds.dart';

/// What a diagram shows. The UI draws these; this file only does the counting,
/// so it is easy to test.
sealed class DiagramSpec {
  const DiagramSpec(this.title);
  final String title;
}

class Slice {
  const Slice(this.label, this.value);
  final String label;
  final double value;
}

class DonutSpec extends DiagramSpec {
  const DonutSpec(super.title, this.slices);
  final List<Slice> slices;
}

class BarsSpec extends DiagramSpec {
  const BarsSpec(super.title, this.bars, {this.unit = ''});
  final List<Slice> bars;
  final String unit;
}

class SeriesPoint {
  const SeriesPoint(this.at, this.value);
  final DateTime at;
  final double value;
}

class LineSpec extends DiagramSpec {
  const LineSpec(super.title, this.points, {this.unit = ''});
  final List<SeriesPoint> points;
  final String unit;
}

/// A calendar heat map: how many times something happened on each day.
class HeatSpec extends DiagramSpec {
  const HeatSpec(super.title, this.days, this.from, this.to, {this.caption = ''});
  final Map<DateTime, int> days;
  final DateTime from;
  final DateTime to;
  final String caption;
}

class DiagramBuilder {
  static const _monthNames = ['янв', 'фев', 'мар', 'апр', 'май', 'июн', 'июл', 'авг', 'сен', 'окт', 'ноя', 'дек'];

  /// The diagrams that make sense for [notes] (a class and everything below
  /// it). [completions] are the times notes were completed, by note id.
  /// [classOf] gives the name of a class id, used to split by subclass.
  static List<DiagramSpec> build(
    List<Note> notes,
    Map<String, List<DateTime>> completions,
    DateTime now, {
    String Function(String classId)? classOf,
  }) {
    final out = <DiagramSpec>[];
    if (notes.isEmpty) return out;
    final kinds = <String, int>{};
    for (final n in notes) {
      kinds[n.kind] = (kinds[n.kind] ?? 0) + 1;
    }
    final families = <String>{
      for (final k in kinds.keys)
        if (NoteKinds.byId(k).diagram != null) NoteKinds.byId(k).diagram!,
    };

    if (families.contains('status')) {
      out.add(_statuses(notes.where((n) => NoteKinds.byId(n.kind).hasStatus).toList()));
      final done = _doneByWeek(notes, completions, now);
      if (done != null) out.add(done);
    }
    if (families.contains('habit')) out.addAll(_habits(notes.where((n) => n.kind == 'habit').toList(), completions, now));
    if (families.contains('money')) out.addAll(_money(notes.where((n) => n.kind == 'expense').toList(), now));
    if (families.contains('series')) out.addAll(_series(notes));
    if (families.contains('rating')) {
      final r = _ratings(notes.where((n) => n.kind == 'book' || n.kind == 'movie').toList());
      if (r != null) out.add(r);
    }
    if (classOf != null) {
      final byClass = <String, int>{};
      for (final n in notes) {
        final c = n.primaryClassId;
        if (c != null) byClass[classOf(c)] = (byClass[classOf(c)] ?? 0) + 1;
      }
      if (byClass.length > 1) {
        out.add(DonutSpec('По подклассам', _slices(byClass)));
      }
    }
    if (kinds.length > 1) {
      out.add(DonutSpec('По типам', _slices({for (final e in kinds.entries) NoteKinds.byId(e.key).name: e.value})));
    }
    out.add(_activity(notes, now));
    return out;
  }

  static List<Slice> _slices(Map<String, int> m) {
    final list = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return [for (final e in list) Slice(e.key, e.value.toDouble())];
  }

  static DonutSpec _statuses(List<Note> notes) {
    final m = <String, int>{};
    for (final n in notes) {
      m[NoteStatus.label(n.status)] = (m[NoteStatus.label(n.status)] ?? 0) + 1;
    }
    return DonutSpec('Статусы', _slices(m));
  }

  /// Completions per week for the last 12 weeks.
  static BarsSpec? _doneByWeek(List<Note> notes, Map<String, List<DateTime>> completions, DateTime now) {
    final weeks = List<double>.filled(12, 0);
    var any = false;
    final start = _weekStart(now);
    void put(DateTime at) {
      final w = start.difference(_weekStart(at)).inDays ~/ 7;
      if (w >= 0 && w < 12) {
        weeks[11 - w] += 1;
        any = true;
      }
    }

    for (final n in notes) {
      final list = completions[n.id];
      if (list != null && list.isNotEmpty) {
        list.forEach(put);
      } else if (n.doneAt != null) {
        put(n.doneAt!);
      }
    }
    if (!any) return null;
    return BarsSpec('Сделано по неделям', [
      for (var i = 0; i < 12; i++) Slice(_weekLabel(start.subtract(Duration(days: 7 * (11 - i)))), weeks[i]),
    ]);
  }

  static List<DiagramSpec> _habits(List<Note> habits, Map<String, List<DateTime>> completions, DateTime now) {
    if (habits.isEmpty) return const [];
    final days = <DateTime, int>{};
    for (final h in habits) {
      for (final t in completions[h.id] ?? const <DateTime>[]) {
        final d = DateTime(t.year, t.month, t.day);
        days[d] = (days[d] ?? 0) + 1;
      }
    }
    final to = DateTime(now.year, now.month, now.day);
    final streak = currentStreak(days.keys, to);
    return [
      HeatSpec('Привычки по дням', days, to.subtract(const Duration(days: 7 * 26 - 1)), to,
          caption: streak == 0 ? 'Серия прервана' : 'Серия: $streak дн. подряд'),
    ];
  }

  /// Days in a row up to [today] (or up to yesterday if today is not done yet).
  static int currentStreak(Iterable<DateTime> days, DateTime today) {
    final set = {for (final d in days) DateTime(d.year, d.month, d.day)};
    var d = DateTime(today.year, today.month, today.day);
    if (!set.contains(d)) d = DateTime(d.year, d.month, d.day - 1);
    var n = 0;
    while (set.contains(d)) {
      n++;
      d = DateTime(d.year, d.month, d.day - 1);
    }
    return n;
  }

  static List<DiagramSpec> _money(List<Note> notes, DateTime now) {
    final spend = notes.where((n) => n.fields['direction'] != 'доход' && n.eventAt != null && _num(n.fields['amount']) != null).toList();
    if (spend.isEmpty) return const [];
    final months = List<double>.filled(6, 0);
    final cats = <String, double>{};
    for (final n in spend) {
      final at = n.eventAt!;
      final back = (now.year - at.year) * 12 + now.month - at.month;
      final v = _num(n.fields['amount'])!;
      if (back >= 0 && back < 6) {
        months[5 - back] += v;
        if (back == 0) {
          final c = (n.fields['category'] as String?)?.trim();
          cats[c == null || c.isEmpty ? 'без категории' : c] = (cats[c == null || c.isEmpty ? 'без категории' : c] ?? 0) + v;
        }
      }
    }
    return [
      BarsSpec('Расходы по месяцам', [
        for (var i = 0; i < 6; i++)
          Slice(_monthNames[DateTime(now.year, now.month - (5 - i)).month - 1], months[i]),
      ]),
      if (cats.isNotEmpty)
        DonutSpec('Расходы за месяц по категориям', [
          for (final e in (cats.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))) Slice(e.key, e.value),
        ]),
    ];
  }

  /// A line per measured thing: health metrics, mood in a journal.
  static List<DiagramSpec> _series(List<Note> notes) {
    final out = <DiagramSpec>[];
    final byMetric = <String, List<SeriesPoint>>{};
    final units = <String, String>{};
    for (final n in notes.where((n) => n.kind == 'health')) {
      final v = _num(n.fields['value']);
      final at = n.eventAt;
      final metric = (n.fields['metric'] as String?)?.trim();
      if (v == null || at == null || metric == null || metric.isEmpty) continue;
      (byMetric[metric] ??= []).add(SeriesPoint(at, v));
      units[metric] = (n.fields['unit'] as String?) ?? '';
    }
    for (final e in byMetric.entries) {
      if (e.value.length < 2) continue;
      e.value.sort((a, b) => a.at.compareTo(b.at));
      out.add(LineSpec(e.key, e.value, unit: units[e.key] ?? ''));
    }
    final mood = <SeriesPoint>[
      for (final n in notes.where((n) => n.kind == 'journal'))
        if (_num(n.fields['mood']) != null) SeriesPoint(n.eventAt ?? n.createdAt, _num(n.fields['mood'])!),
    ]..sort((a, b) => a.at.compareTo(b.at));
    if (mood.length >= 2) out.add(LineSpec('Настроение', mood));
    return out;
  }

  static BarsSpec? _ratings(List<Note> notes) {
    final h = List<double>.filled(5, 0);
    var any = false;
    for (final n in notes) {
      final r = _num(n.fields['rating']);
      if (r != null && r >= 1 && r <= 5) {
        h[r.round() - 1] += 1;
        any = true;
      }
    }
    if (!any) return null;
    return BarsSpec('Оценки', [for (var i = 0; i < 5; i++) Slice('${i + 1}', h[i])]);
  }

  /// Notes created per week, the last 12 weeks.
  static BarsSpec _activity(List<Note> notes, DateTime now) {
    final weeks = List<double>.filled(12, 0);
    final start = _weekStart(now);
    for (final n in notes) {
      final w = start.difference(_weekStart(n.createdAt)).inDays ~/ 7;
      if (w >= 0 && w < 12) weeks[11 - w] += 1;
    }
    return BarsSpec('Новые заметки по неделям', [
      for (var i = 0; i < 12; i++) Slice(_weekLabel(start.subtract(Duration(days: 7 * (11 - i)))), weeks[i]),
    ]);
  }

  static DateTime _weekStart(DateTime d) => DateTime(d.year, d.month, d.day - (d.weekday - 1));

  static String _weekLabel(DateTime d) => '${d.day}.${d.month.toString().padLeft(2, '0')}';

  static double? _num(Object? v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v.replaceAll(',', '.').replaceAll(' ', ''));
    return null;
  }
}
