/// A calendar event read from an .ics file (what Google Calendar exports).
class IcsEvent {
  const IcsEvent({
    required this.uid,
    required this.title,
    required this.description,
    required this.start,
    required this.allDay,
    required this.repeat,
    this.approximate = false,
  });

  final String uid;
  final String title;
  final String description;

  /// Local time. For all-day events 09:00 of that day.
  final DateTime start;
  final bool allDay;

  /// none, daily, weekly, monthly or yearly.
  final String repeat;

  /// The file had a repeat rule that is simplified here (every 2 weeks, on
  /// given weekdays, and so on).
  final bool approximate;
}

/// Reads VEVENT blocks: title, description, start, simple repeat rules.
/// Not a full iCalendar implementation: exceptions, time zone definitions and
/// attendees are ignored.
class IcsParser {
  static List<IcsEvent> parse(String text) {
    final lines = _unfold(text);
    final events = <IcsEvent>[];
    Map<String, String>? cur;
    Map<String, String> params = {};
    for (final line in lines) {
      if (line == 'BEGIN:VEVENT') {
        cur = {};
        params = {};
        continue;
      }
      if (line == 'END:VEVENT') {
        final e = cur == null ? null : _toEvent(cur, params);
        if (e != null) events.add(e);
        cur = null;
        continue;
      }
      if (cur == null) continue;
      final colon = line.indexOf(':');
      if (colon < 0) continue;
      final head = line.substring(0, colon);
      final value = line.substring(colon + 1);
      final semi = head.indexOf(';');
      final name = (semi < 0 ? head : head.substring(0, semi)).toUpperCase();
      cur.putIfAbsent(name, () => value);
      if (semi >= 0) params.putIfAbsent(name, () => head.substring(semi + 1).toUpperCase());
    }
    return events;
  }

  /// A line starting with a space or tab continues the previous one.
  static List<String> _unfold(String text) {
    final out = <String>[];
    for (final raw in text.split(RegExp(r'\r?\n'))) {
      if ((raw.startsWith(' ') || raw.startsWith('\t')) && out.isNotEmpty) {
        out[out.length - 1] += raw.substring(1);
      } else {
        out.add(raw);
      }
    }
    return out;
  }

  static String unescape(String s) => s
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\N', '\n')
      .replaceAll(r'\,', ',')
      .replaceAll(r'\;', ';')
      .replaceAll(r'\\', r'\');

  static IcsEvent? _toEvent(Map<String, String> p, Map<String, String> params) {
    if ((p['STATUS'] ?? '').toUpperCase() == 'CANCELLED') return null;
    final startRaw = p['DTSTART'];
    if (startRaw == null) return null;
    final allDay = (params['DTSTART'] ?? '').contains('VALUE=DATE') && !startRaw.contains('T') || startRaw.length == 8;
    final start = _parseDate(startRaw, allDay);
    if (start == null) return null;

    var repeat = 'none';
    var approximate = false;
    final rule = p['RRULE'];
    if (rule != null) {
      final parts = {
        for (final kv in rule.split(';'))
          if (kv.contains('=')) kv.substring(0, kv.indexOf('=')).toUpperCase(): kv.substring(kv.indexOf('=') + 1),
      };
      switch ((parts['FREQ'] ?? '').toUpperCase()) {
        case 'DAILY':
          repeat = 'daily';
        case 'WEEKLY':
          repeat = 'weekly';
        case 'MONTHLY':
          repeat = 'monthly';
        case 'YEARLY':
          repeat = 'yearly';
      }
      final interval = int.tryParse(parts['INTERVAL'] ?? '1') ?? 1;
      if (interval != 1 || parts.containsKey('BYDAY') && parts['FREQ']?.toUpperCase() != 'WEEKLY' || parts.containsKey('BYSETPOS')) {
        approximate = true;
      }
      if (parts['FREQ']?.toUpperCase() == 'WEEKLY' && (parts['BYDAY'] ?? '').contains(',')) approximate = true;
    }

    final title = unescape(p['SUMMARY'] ?? '').trim();
    return IcsEvent(
      uid: p['UID'] ?? '$startRaw|$title',
      title: title.isEmpty ? 'Событие' : title,
      description: unescape(p['DESCRIPTION'] ?? '').trim(),
      start: allDay ? DateTime(start.year, start.month, start.day, 9) : start,
      allDay: allDay,
      repeat: repeat,
      approximate: approximate,
    );
  }

  /// 20260312, 20260312T090000 (local) or 20260312T090000Z (UTC).
  static DateTime? _parseDate(String s, bool allDay) {
    final m = RegExp(r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?)?(Z)?$').firstMatch(s.trim());
    if (m == null) return null;
    final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
    final h = int.tryParse(m[4] ?? '') ?? 0, mi = int.tryParse(m[5] ?? '') ?? 0, sec = int.tryParse(m[6] ?? '') ?? 0;
    if (allDay) return DateTime(y, mo, d);
    return m[7] == 'Z' ? DateTime.utc(y, mo, d, h, mi, sec).toLocal() : DateTime(y, mo, d, h, mi, sec);
  }
}
