import '../data/models.dart';
import 'note_kinds.dart';
import 'reminder_rules.dart';

/// One notification to hand to the operating system.
class PlannedNotification {
  const PlannedNotification({
    required this.id,
    required this.noteId,
    required this.title,
    required this.body,
    required this.at,
  });

  /// Stable for the same note and time, so re-planning gives the same ids.
  final int id;
  final String noteId;
  final String title;
  final String body;
  final DateTime at;
}

/// The next time an event happens (for the "soon" screen).
class UpcomingEvent {
  const UpcomingEvent(this.note, this.at);
  final Note note;
  final DateTime at;
}

/// Turns notes with dates into the list of notifications to schedule. Pure:
/// no clock, no plugins, so it is easy to test.
class ReminderPlanner {
  static Repeat parseRepeat(String s) {
    for (final r in Repeat.values) {
      if (r.name == s) return r;
    }
    return Repeat.none;
  }

  /// The nearest [limit] notifications in the next [horizon]. iOS keeps only
  /// the 64 soonest pending notifications, so the plan is re-made whenever the
  /// app starts or notes change.
  static List<PlannedNotification> plan({
    required Iterable<Note> notes,
    required List<int> Function(Note) leadFor,
    required DateTime now,
    Duration horizon = const Duration(days: 400),
    int limit = 60,
  }) {
    final out = <PlannedNotification>[];
    for (final n in notes) {
      final at = n.eventAt;
      if (at == null || n.archived || NoteStatus.isFinished(n.status)) continue;
      final repeat = parseRepeat(n.repeat);
      for (final lead in leadFor(n).toSet()) {
        final rule = ReminderRule(
          anchor: at,
          repeat: repeat,
          leadTimes: [Duration(minutes: lead)],
        );
        for (final fire in rule.fireTimes(from: now, until: now.add(horizon), limit: 20)) {
          out.add(PlannedNotification(
            id: _id(n.id, fire),
            noteId: n.id,
            title: n.title,
            body: whenLabel(lead),
            at: fire,
          ));
        }
      }
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out.length > limit ? out.sublist(0, limit) : out;
  }

  /// The next occurrence of every dated note within [days], soonest first.
  static List<UpcomingEvent> upcoming(Iterable<Note> notes, DateTime now, {int days = 60}) {
    final end = now.add(Duration(days: days));
    final out = <UpcomingEvent>[];
    for (final n in notes) {
      final at = n.eventAt;
      if (at == null || n.archived || NoteStatus.isFinished(n.status)) continue;
      final rule = ReminderRule(anchor: at, repeat: parseRepeat(n.repeat));
      // Include events that started today earlier (so "today" stays visible).
      final from = DateTime(now.year, now.month, now.day).subtract(const Duration(seconds: 1));
      final next = rule.nextOccurrenceAfter(from);
      if (next != null && !next.isAfter(end)) out.add(UpcomingEvent(n, next));
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out;
  }

  /// Unfinished tasks and the like whose date is before today.
  static List<UpcomingEvent> overdue(Iterable<Note> notes, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final out = <UpcomingEvent>[];
    for (final n in notes) {
      final at = n.eventAt;
      if (at == null || n.archived || NoteStatus.isFinished(n.status) || n.repeat != 'none') continue;
      if (!NoteKinds.byId(n.kind).hasStatus) continue;
      if (at.isBefore(today)) out.add(UpcomingEvent(n, at));
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out;
  }

  /// "Через 2 дн.", "Сейчас": what the reminder says about the lead time.
  static String whenLabel(int minutes) {
    if (minutes <= 0) return 'Сейчас';
    if (minutes < 60) return 'Через $minutes мин';
    if (minutes < 1440) return 'Через ${minutes ~/ 60} ч';
    final d = minutes ~/ 1440;
    if (d % 7 == 0) return 'Через ${d ~/ 7} нед.';
    return 'Через $d дн.';
  }

  static int _id(String noteId, DateTime fire) {
    var h = 0x811C9DC5;
    for (final u in '$noteId|${fire.millisecondsSinceEpoch}'.codeUnits) {
      h ^= u;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return h & 0x7FFFFFFF;
  }
}
