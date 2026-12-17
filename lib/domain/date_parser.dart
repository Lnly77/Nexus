/// What [DateParser] found in a text.
class ParsedDate {
  const ParsedDate({
    this.at,
    this.timeGiven = false,
    this.repeat = 'none',
    required this.rest,
  });

  /// The date and time, local. Null when the text has no date.
  final DateTime? at;
  final bool timeGiven;

  /// none, daily, weekly, monthly or yearly.
  final String repeat;

  /// The text without the words that made the date.
  final String rest;
}

/// Finds a date, a time and a repeat in a Russian phrase: "завтра в 9",
/// "в пятницу в 18:30", "12 марта", "через 2 недели", "каждый год 12 марта".
/// Rule based and local: no network, no model.
class DateParser {
  static const _months = [
    'январ', 'феврал', 'март', 'апрел', 'ма', 'июн', 'июл', 'август', 'сентябр', 'октябр', 'ноябр', 'декабр',
  ];
  static const _weekdays = ['понедельник', 'вторник', 'сред', 'четверг', 'пятниц', 'суббот', 'воскресень'];

  static RegExp _re(String body) => RegExp(
        '(?<![\\p{L}\\p{N}])(?:$body)(?![\\p{L}\\p{N}])',
        unicode: true,
      );

  static final _wd = '(понедельник|вторник|среду|среда|четверг|пятницу|пятница|субботу|суббота|воскресенье)';
  static final _rxRepeatDaily = _re('каждый\\s+день|ежедневно');
  static final _rxRepeatWeekday = _re('кажд(?:ый|ую|ое)\\s+$_wd');
  static final _rxRepeatWeekly = _re('каждую\\s+неделю|еженедельно');
  static final _rxRepeatMonthly = _re('каждый\\s+месяц|ежемесячно');
  static final _rxRepeatYearly = _re('каждый\\s+год|ежегодно');
  static final _rxHalfHour = _re('через\\s+полчаса');
  static final _rxIn = _re('через\\s+(?:(\\d+)\\s*)?(минут\\p{L}*|мин|час\\p{L}*|дн\\p{L}*|ден\\p{L}*|недел\\p{L}*|месяц\\p{L}*)');
  static final _rxWeekday = _re('(?:(?:в|во|на)\\s+)?(?:следующ\\p{L}+\\s+)?$_wd');
  static final _rxDateWords = _re(
      '(\\d{1,2})\\s+(января|февраля|марта|апреля|мая|июня|июля|августа|сентября|октября|ноября|декабря)(?:\\s+(\\d{4}))?');
  static final _rxDateDots = RegExp(
      r'(?<![\p{L}\p{N}.,:])(\d{1,2})[./](\d{1,2})(?:[./](\d{4}|\d{2}))?(?![\p{L}\p{N}:]|[.,]\d)(?!\s*(?:кг|г(?![\p{L}])|л(?![\p{L}])|мл|руб|₽|%|евро))',
      unicode: true);
  static final _rxTimeAt = _re('(?:в|к)\\s+(\\d{1,2})(?::(\\d{2}))?(?:\\s*(утра|дня|вечера|ночи))?(?![\\d:])');
  static final _rxTimeColon = RegExp(r'(?<![\p{L}\p{N}:])(\d{1,2}):(\d{2})(?![\d:])', unicode: true);
  static final _rxNoon = _re('в\\s+полдень');
  static final _rxPart = _re('утром|днём|днем|вечером');
  static final _rxRel = _re('сегодня|завтра|послезавтра|вчера');

  static ParsedDate parse(String text, DateTime now) {
    final original = text;
    var low = text.toLowerCase();
    if (low.length != original.length) low = original; // exotic characters: skip lowercasing
    final blank = <List<int>>[];
    String eat(RegExpMatch m) {
      blank.add([m.start, m.end]);
      final s = low.substring(0, m.start) + ' ' * (m.end - m.start) + low.substring(m.end);
      return s;
    }

    var repeat = 'none';
    int? repeatWeekday;
    DateTime? date; // date part, midnight
    int? hour, minute;
    var exactNow = false; // "in 2 hours": the moment itself, not a date
    DateTime? moment;

    RegExpMatch? m;
    // repeat
    if ((m = _rxRepeatDaily.firstMatch(low)) != null) {
      repeat = 'daily';
      low = eat(m!);
    } else if ((m = _rxRepeatWeekday.firstMatch(low)) != null) {
      repeat = 'weekly';
      repeatWeekday = _weekdayOf(m!.group(1)!);
      low = eat(m);
    } else if ((m = _rxRepeatWeekly.firstMatch(low)) != null) {
      repeat = 'weekly';
      low = eat(m!);
    } else if ((m = _rxRepeatMonthly.firstMatch(low)) != null) {
      repeat = 'monthly';
      low = eat(m!);
    } else if ((m = _rxRepeatYearly.firstMatch(low)) != null) {
      repeat = 'yearly';
      low = eat(m!);
    }

    // relative: "in 2 weeks", "in an hour"
    if ((m = _rxHalfHour.firstMatch(low)) != null) {
      moment = now.add(const Duration(minutes: 30));
      exactNow = true;
      low = eat(m!);
    } else if ((m = _rxIn.firstMatch(low)) != null) {
      final n = int.tryParse(m!.group(1) ?? '') ?? 1;
      final unit = m.group(2)!;
      if (unit.startsWith('мин')) {
        moment = now.add(Duration(minutes: n));
        exactNow = true;
      } else if (unit.startsWith('час')) {
        moment = now.add(Duration(hours: n));
        exactNow = true;
      } else if (unit.startsWith('дн') || unit.startsWith('ден')) {
        date = DateTime(now.year, now.month, now.day + n);
      } else if (unit.startsWith('недел')) {
        date = DateTime(now.year, now.month, now.day + 7 * n);
      } else {
        date = DateTime(now.year, now.month + n, now.day);
      }
      low = eat(m);
    }

    // weekday: "on Friday", "next Monday"
    if (date == null && moment == null && (m = _rxWeekday.firstMatch(low)) != null) {
      final target = _weekdayOf(m!.group(1)!);
      var add = (target - now.weekday + 7) % 7;
      if (add == 0) add = 7;
      date = DateTime(now.year, now.month, now.day + add);
      low = eat(m);
    } else if (repeatWeekday != null && date == null) {
      var add = (repeatWeekday - now.weekday + 7) % 7;
      if (add == 0) add = 7;
      date = DateTime(now.year, now.month, now.day + add);
    }

    // explicit date
    if (date == null && moment == null) {
      if ((m = _rxDateWords.firstMatch(low)) != null) {
        final d = int.parse(m!.group(1)!);
        final mo = _months.indexWhere((p) => m!.group(2)!.startsWith(p)) + 1;
        final y = int.tryParse(m.group(3) ?? '');
        date = _explicit(d, mo, y, now);
        if (date != null) low = eat(m);
      } else if ((m = _rxDateDots.firstMatch(low)) != null) {
        final d = int.parse(m!.group(1)!), mo = int.parse(m.group(2)!);
        var y = int.tryParse(m.group(3) ?? '');
        if (y != null && y < 100) y += 2000;
        date = _explicit(d, mo, y, now);
        if (date != null) low = eat(m);
      }
    }

    // today, tomorrow
    if (date == null && moment == null && (m = _rxRel.firstMatch(low)) != null) {
      final off = switch (m!.group(0)!) {
        'сегодня' => 0,
        'завтра' => 1,
        'послезавтра' => 2,
        _ => -1,
      };
      date = DateTime(now.year, now.month, now.day + off);
      low = eat(m);
    }

    // time
    if ((m = _rxTimeAt.firstMatch(low)) != null) {
      final h = int.parse(m!.group(1)!);
      final mi = int.tryParse(m.group(2) ?? '') ?? 0;
      if (h <= 24 && mi < 60) {
        hour = _withPart(h, m.group(3));
        minute = mi;
        low = eat(m);
      }
    }
    if (hour == null && (m = _rxTimeColon.firstMatch(low)) != null) {
      final h = int.parse(m!.group(1)!), mi = int.parse(m.group(2)!);
      if (h <= 24 && mi < 60) {
        hour = h % 24;
        minute = mi;
        low = eat(m);
      }
    }
    if (hour == null && (m = _rxNoon.firstMatch(low)) != null) {
      hour = 12;
      minute = 0;
      low = eat(m!);
    }
    if (hour == null && (m = _rxPart.firstMatch(low)) != null) {
      hour = switch (m!.group(0)!) {
        'утром' => 9,
        'вечером' => 19,
        _ => 13,
      };
      minute = 0;
      low = eat(m);
    }

    // put it together
    DateTime? at;
    var timeGiven = hour != null || exactNow;
    if (exactNow) {
      at = DateTime(moment!.year, moment.month, moment.day, moment.hour, moment.minute);
    } else if (date != null) {
      if (hour != null) {
        at = DateTime(date.year, date.month, date.day, hour, minute ?? 0);
      } else if (date == DateTime(now.year, now.month, now.day) && repeat == 'none') {
        // "today" without a time: this evening, or the next full hour
        final evening = DateTime(now.year, now.month, now.day, 18);
        at = evening.isAfter(now) ? evening : DateTime(now.year, now.month, now.day, now.hour + 1);
      } else {
        at = DateTime(date.year, date.month, date.day, 9);
      }
    } else if (hour != null) {
      var t = DateTime(now.year, now.month, now.day, hour, minute ?? 0);
      if (!t.isAfter(now)) t = DateTime(now.year, now.month, now.day + 1, hour, minute ?? 0);
      at = t;
    } else if (repeat != 'none') {
      // "every day" without a time: starts tomorrow morning
      at = DateTime(now.year, now.month, now.day + 1, 9);
    }

    final rest = _clean(original, blank);
    return ParsedDate(at: at, timeGiven: timeGiven, repeat: repeat, rest: rest);
  }

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  static int _weekdayOf(String name) {
    for (var i = 0; i < _weekdays.length; i++) {
      if (name.startsWith(_weekdays[i])) return i + 1;
    }
    return 1;
  }

  /// A date without a year means the next time it comes.
  static DateTime? _explicit(int d, int mo, int? y, DateTime now) {
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    final today = _day(now);
    if (y != null) return DateTime(y, mo, d);
    var t = DateTime(now.year, mo, d);
    if (t.isBefore(today)) t = DateTime(now.year + 1, mo, d);
    // 31 February and the like roll over into the next month: reject
    if (t.month != mo) return null;
    return t;
  }

  static int _withPart(int h, String? part) {
    switch (part) {
      case 'утра':
        return h == 12 ? 0 : h;
      case 'дня':
        return h < 12 ? h + 12 : h;
      case 'вечера':
        return h < 12 ? h + 12 : h;
      case 'ночи':
        return h == 12 ? 0 : (h < 6 ? h : (h < 12 ? h + 12 : h));
      default:
        return h % 24;
    }
  }

  static String _clean(String text, List<List<int>> spans) {
    if (spans.isEmpty) return text.trim();
    final chars = text.split('');
    for (final s in spans) {
      for (var i = s[0]; i < s[1] && i < chars.length; i++) {
        chars[i] = ' ';
      }
    }
    var t = chars.join().replaceAll(RegExp(r'\s+'), ' ').trim();
    t = t.replaceAll(RegExp(r'^[,;:\-–—\s]+|[,;:\-–—\s]+$'), '');
    // a preposition left hanging at the end ("... в")
    t = t.replaceAll(RegExp(r'\s+(?:в|на|к|во)$'), '');
    return t.trim();
  }
}
