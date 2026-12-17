/// Pure scheduling rules for reminders. No Flutter, no I/O, no clock access:
/// everything is computed from the values passed in, so it is easy to test.
///
/// All times are treated as the same kind as [ReminderRule.anchor]
/// (local time in the app). Local wall-clock time is preserved across
/// daylight-saving changes because dates are rebuilt, not shifted by durations.
enum Repeat { none, daily, weekly, monthly, yearly }

class ReminderRule {
  const ReminderRule({
    required this.anchor,
    this.repeat = Repeat.none,
    this.leadTimes = const [Duration.zero],
  });

  /// The first occurrence of the event (for a birthday: the first birthday date).
  final DateTime anchor;
  final Repeat repeat;

  /// How long before each occurrence a reminder fires.
  /// For example [7 days, 1 day, 0] = a week before, a day before, at the time.
  final List<Duration> leadTimes;

  /// The n-th occurrence (0 is the anchor). Monthly and yearly rules clamp the
  /// day to the length of the month, so Jan 31 gives Feb 28 and Mar 31 again,
  /// and Feb 29 gives Feb 28 in non-leap years. Returns null if there is none.
  DateTime? occurrence(int n) {
    if (n < 0) return null;
    switch (repeat) {
      case Repeat.none:
        return n == 0 ? anchor : null;
      case Repeat.daily:
        return _make(anchor.year, anchor.month, anchor.day + n);
      case Repeat.weekly:
        return _make(anchor.year, anchor.month, anchor.day + 7 * n);
      case Repeat.monthly:
        final months = anchor.month - 1 + n;
        return _clamped(anchor.year + months ~/ 12, months % 12 + 1);
      case Repeat.yearly:
        return _clamped(anchor.year + n, anchor.month);
    }
  }

  /// The first occurrence strictly after [after], or null if there is none.
  DateTime? nextOccurrenceAfter(DateTime after) {
    final n = _indexAfter(after);
    return n == null ? null : occurrence(n);
  }

  /// All reminder times in the range ([from], [until]], sorted, at most [limit].
  /// The scheduler plans these as system notifications.
  List<DateTime> fireTimes({
    required DateTime from,
    required DateTime until,
    int limit = 64,
  }) {
    if (leadTimes.isEmpty) return const [];
    final maxLead = leadTimes.reduce((a, b) => a > b ? a : b);
    final n = _indexAfter(from);
    if (n == null) return const [];

    final out = <DateTime>{};
    var current = n;
    for (var guard = 0; guard < 2000; guard++, current++) {
      final o = occurrence(current);
      if (o == null || o.subtract(maxLead).isAfter(until)) break;
      for (final lead in leadTimes) {
        final fire = o.subtract(lead);
        if (fire.isAfter(from) && !fire.isAfter(until)) out.add(fire);
      }
    }
    final sorted = out.toList()..sort();
    return sorted.length > limit ? sorted.sublist(0, limit) : sorted;
  }

  int? _indexAfter(DateTime after) {
    var n = _estimateIndex(after);
    n = n > 0 ? n - 1 : 0;
    for (var i = 0; i < 500; i++, n++) {
      final o = occurrence(n);
      if (o == null) return null;
      if (o.isAfter(after)) return n;
    }
    return null;
  }

  int _estimateIndex(DateTime after) {
    int v;
    switch (repeat) {
      case Repeat.none:
        return 0;
      case Repeat.daily:
        v = after.difference(anchor).inDays;
      case Repeat.weekly:
        v = after.difference(anchor).inDays ~/ 7;
      case Repeat.monthly:
        v = (after.year - anchor.year) * 12 + after.month - anchor.month;
      case Repeat.yearly:
        v = after.year - anchor.year;
    }
    return v < 0 ? 0 : v;
  }

  DateTime _make(int y, int m, int d) => anchor.isUtc
      ? DateTime.utc(y, m, d, anchor.hour, anchor.minute)
      : DateTime(y, m, d, anchor.hour, anchor.minute);

  DateTime _clamped(int y, int m) {
    final last = DateTime.utc(y, m + 1, 0).day;
    return _make(y, m, anchor.day > last ? last : anchor.day);
  }
}
