import '../data/models.dart';
import 'note_kinds.dart';
import 'text_norm.dart';

/// A search phrase turned into filters plus the words that remain to search by.
/// "задачи на этой неделе", "что я записал про домофон в прошлом месяце",
/// "просроченные", "тип:расход в марте", "класс:Дом статус:открыто".
class SearchFilters {
  const SearchFilters({
    this.kinds = const {},
    this.statuses = const {},
    this.overdue = false,
    this.includeArchived = false,
    this.from,
    this.to,
    this.months = const {},
    this.classText,
    this.person,
    this.freeText = '',
    this.explain = const [],
    this.fromWords = false,
  });

  final Set<String> kinds;
  final Set<String> statuses;
  final bool overdue;
  final bool includeArchived;

  /// A date range [from, to).
  final DateTime? from;
  final DateTime? to;

  /// Months of the year (1..12) for "в марте".
  final Set<int> months;
  final String? classText;
  final String? person;
  final String freeText;

  /// What was understood, for the user to see.
  final List<String> explain;

  /// A type or a status came from an ordinary word (not an operator), so an
  /// empty result may be retried as a plain text search.
  final bool fromWords;

  bool get isPlain =>
      kinds.isEmpty &&
      statuses.isEmpty &&
      !overdue &&
      !includeArchived &&
      from == null &&
      to == null &&
      months.isEmpty &&
      classText == null &&
      person == null;
}

class SmartSearchResult {
  const SmartSearchResult(this.notes, this.explain);
  final List<Note> notes;
  final List<String> explain;
}

class SearchQuery {
  static const _kindWords = {
    'задач': 'task',
    'событ': 'event',
    'встреч': 'meeting',
    'привычк': 'habit',
    'иде': 'idea',
    'вопрос': 'question',
    'решен': 'decision',
    'цитат': 'quote',
    'проект': 'project',
    'книг': 'book',
    'фильм': 'movie',
    'сериал': 'movie',
    'рецепт': 'recipe',
    'ссылк': 'link',
    'расход': 'expense',
    'затрат': 'expense',
    'контакт': 'person',
    'подарк': 'gift',
    'поездк': 'trip',
    'курс': 'course',
    'справк': 'reference',
    'списк': 'list',
    'термин': 'definition',
    'черновик': 'draft',
    'разговор': 'conversation',
    'здоровь': 'health',
  };

  static const _openStatuses = {
    NoteStatus.open,
    NoteStatus.inProgress,
    NoteStatus.waiting
  };

  static const _fillers = {
    'что',
    'я',
    'мне',
    'меня',
    'у',
    'записал',
    'записала',
    'записали',
    'найди',
    'найти',
    'покажи',
    'показать',
    'все',
    'всё',
    'мои',
    'мой',
    'моё',
    'про',
    'о',
    'об',
    'есть',
    'было',
    'какие',
    'какой',
    'где',
    'по',
    'на',
    'за',
    'в',
    'во',
  };

  static const _months = [
    'январ',
    'феврал',
    'март',
    'апрел',
    'ма',
    'июн',
    'июл',
    'август',
    'сентябр',
    'октябр',
    'ноябр',
    'декабр'
  ];

  static RegExp _re(String body) =>
      RegExp('(?<![\\p{L}\\p{N}])(?:$body)(?![\\p{L}\\p{N}])',
          unicode: true, caseSensitive: false);

  static final _operator = RegExp(
      '(?<![\\p{L}\\p{N}])(тип|kind|класс|class|статус|status|до|before|после|after|с|with):("[^"]+"|\\S+)',
      unicode: true,
      caseSensitive: false);

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
  static DateTime _monday(DateTime d) =>
      DateTime(d.year, d.month, d.day - (d.weekday - 1));

  static SearchFilters parse(String raw, DateTime now) {
    final text = raw.trim();
    if (text.startsWith('"') && text.endsWith('"') && text.length > 1) {
      return SearchFilters(freeText: text.substring(1, text.length - 1));
    }
    var work = text;
    final kinds = <String>{}, statuses = <String>{};
    var overdue = false, archive = false, fromWords = false;
    DateTime? from, to;
    final months = <int>{};
    String? classText, person;
    final explain = <String>[];

    String blank(String s, Match m) =>
        s.replaceRange(m.start, m.end, ' ' * (m.end - m.start));

    // 1. operators
    for (final m in _operator.allMatches(work).toList()) {
      final key = m.group(1)!.toLowerCase();
      var val = m.group(2)!;
      if (val.startsWith('"')) val = val.substring(1, val.length - 1);
      switch (key) {
        case 'тип' || 'kind':
          final k = NoteKinds.all
              .where((k) =>
                  k.id == val.toLowerCase() ||
                  TextNorm.normalize(k.name)
                      .startsWith(TextNorm.normalize(val)))
              .firstOrNull;
          if (k != null) {
            kinds.add(k.id);
            explain.add('Тип: ${k.name.toLowerCase()}');
          }
        case 'класс' || 'class':
          classText = val;
          explain.add('Класс: $val');
        case 'статус' || 'status':
          final s = _statusOf(TextNorm.normalize(val));
          if (s != null) {
            statuses.addAll(s.$1);
            overdue = overdue || s.$2;
            archive = archive || s.$3;
            explain.add('Статус: $val');
          }
        case 'до' || 'before':
          final d = _parseDay(val, now);
          if (d != null) {
            to = d.add(const Duration(days: 1));
            explain.add('До ${d.day}.${d.month}.${d.year}');
          }
        case 'после' || 'after':
          final d = _parseDay(val, now);
          if (d != null) {
            from = d;
            explain.add('После ${d.day}.${d.month}.${d.year}');
          }
        case 'с' || 'with':
          person = val;
          explain.add('С: $val');
      }
      work = blank(work, m);
    }

    // 2. one date phrase
    final today = _day(now);
    final weekStart = _monday(now);
    final monthStart = DateTime(now.year, now.month);
    final phrases =
        <(RegExp, String, DateTime Function(), DateTime Function())>[
      (
        _re('на\\s+следующей\\s+неделе|следующ\\p{L}+\\s+недел\\p{L}+'),
        'на следующей неделе',
        () => weekStart.add(const Duration(days: 7)),
        () => weekStart.add(const Duration(days: 14))
      ),
      (
        _re('на\\s+прошлой\\s+неделе|за\\s+прошлую\\s+неделю|прошл\\p{L}+\\s+недел\\p{L}+'),
        'на прошлой неделе',
        () => weekStart.subtract(const Duration(days: 7)),
        () => weekStart
      ),
      (
        _re('на\\s+этой\\s+неделе|за\\s+эту\\s+неделю|на\\s+неделе|эта\\s+неделя'),
        'на этой неделе',
        () => weekStart,
        () => weekStart.add(const Duration(days: 7))
      ),
      (
        _re('в\\s+следующем\\s+месяце'),
        'в следующем месяце',
        () => DateTime(now.year, now.month + 1),
        () => DateTime(now.year, now.month + 2)
      ),
      (
        _re('в\\s+прошлом\\s+месяце|за\\s+прошлый\\s+месяц'),
        'в прошлом месяце',
        () => DateTime(now.year, now.month - 1),
        () => monthStart
      ),
      (
        _re('в\\s+этом\\s+месяце|за\\s+этот\\s+месяц'),
        'в этом месяце',
        () => monthStart,
        () => DateTime(now.year, now.month + 1)
      ),
      (
        _re('в\\s+этом\\s+году|за\\s+этот\\s+год'),
        'в этом году',
        () => DateTime(now.year),
        () => DateTime(now.year + 1)
      ),
      (
        _re('послезавтра'),
        'послезавтра',
        () => today.add(const Duration(days: 2)),
        () => today.add(const Duration(days: 3))
      ),
      (
        _re('завтра'),
        'завтра',
        () => today.add(const Duration(days: 1)),
        () => today.add(const Duration(days: 2))
      ),
      (
        _re('вчера'),
        'вчера',
        () => today.subtract(const Duration(days: 1)),
        () => today
      ),
      (
        _re('сегодня'),
        'сегодня',
        () => today,
        () => today.add(const Duration(days: 1))
      ),
    ];
    var gotRange = from != null || to != null;
    if (!gotRange) {
      for (final (rx, label, a, b) in phrases) {
        final m = rx.firstMatch(work);
        if (m == null) continue;
        from = a();
        to = b();
        explain.add('Срок: $label');
        work = blank(work, m);
        gotRange = true;
        break;
      }
    }
    if (!gotRange) {
      final m =
          _re('в\\s+(январе|феврале|марте|апреле|мае|июне|июле|августе|сентябре|октябре|ноябре|декабре)')
              .firstMatch(work);
      if (m != null) {
        final i = _months.indexWhere((p) => m.group(1)!.startsWith(p));
        months.add(i + 1);
        explain.add('Месяц: ${m.group(1)}');
        work = blank(work, m);
      }
    }

    // 3. words: types, statuses, fillers
    final free = <String>[];
    for (final word in work.split(RegExp(r'\s+')).where((w) => w.isNotEmpty)) {
      final n = TextNorm.normalize(word);
      if (n.isEmpty) continue;
      final kind = _kindWords[TextNorm.stem(n)];
      if (kind != null) {
        kinds.add(kind);
        fromWords = true;
        explain.add('Тип: ${NoteKinds.byId(kind).name.toLowerCase()}');
        continue;
      }
      final st = _statusOf(n);
      if (st != null) {
        statuses.addAll(st.$1);
        overdue = overdue || st.$2;
        archive = archive || st.$3;
        fromWords = true;
        explain.add(NoteStatusLabel.of(n));
        continue;
      }
      if (_fillers.contains(n)) continue;
      free.add(word);
    }
    final freeText = free.join(' ');
    final f = SearchFilters(
      kinds: kinds,
      statuses: statuses,
      overdue: overdue,
      includeArchived: archive,
      from: from,
      to: to,
      months: months,
      classText: classText,
      person: person,
      freeText: freeText,
      explain: explain,
      fromWords: fromWords,
    );
    // nothing recognized: the phrase is just words, search them all
    return f.isPlain ? SearchFilters(freeText: text) : f;
  }

  /// (statuses, overdue, archive) for a word, or null.
  static (Set<String>, bool, bool)? _statusOf(String n) {
    bool starts(List<String> p) => p.any(n.startsWith);
    if (starts(['невыполн', 'открыт', 'незаверш', 'активн', 'текущ', 'open']))
      return (_openStatuses, false, false);
    if (starts(['выполнен', 'сделан', 'заверш', 'готов', 'done']))
      return ({NoteStatus.done}, false, false);
    if (starts(['отложен', 'ждущ', 'ожидающ', 'waiting']))
      return ({NoteStatus.waiting}, false, false);
    if (starts(['отменен', 'cancel']))
      return ({NoteStatus.cancelled}, false, false);
    if (starts(['просрочен', 'overdue']))
      return (const <String>{}, true, false);
    if (starts(['архив', 'archive'])) return (const <String>{}, false, true);
    return null;
  }

  /// 2026-12-31, 31.12.2026 or 31.12 (this or next year).
  static DateTime? _parseDay(String v, DateTime now) {
    final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(v);
    if (iso != null)
      return DateTime(
          int.parse(iso[1]!), int.parse(iso[2]!), int.parse(iso[3]!));
    final dm =
        RegExp(r'^(\d{1,2})[./](\d{1,2})(?:[./](\d{4}))?$').firstMatch(v);
    if (dm != null) {
      final y = int.tryParse(dm[3] ?? '') ?? now.year;
      return DateTime(y, int.parse(dm[2]!), int.parse(dm[1]!));
    }
    return null;
  }
}

/// A short label for a status word, for the "understood as" line.
class NoteStatusLabel {
  static String of(String normalizedWord) {
    if (normalizedWord.startsWith('просрочен')) return 'Просрочено';
    if (normalizedWord.startsWith('архив')) return 'Включая архив';
    if (normalizedWord.startsWith('отложен') ||
        normalizedWord.startsWith('ждущ') ||
        normalizedWord.startsWith('ожидающ')) return 'Ждёт';
    if (normalizedWord.startsWith('отменен')) return 'Отменено';
    if (normalizedWord.startsWith('невыполн') ||
        normalizedWord.startsWith('открыт') ||
        normalizedWord.startsWith('незаверш') ||
        normalizedWord.startsWith('активн') ||
        normalizedWord.startsWith('текущ')) return 'Не выполнено';
    return 'Выполнено';
  }
}
