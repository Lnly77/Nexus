import 'dart:math' as math;

import '../data/models.dart';
import 'date_parser.dart';
import 'note_kinds.dart';
import 'text_norm.dart';

class ClassGuess {
  const ClassGuess(this.classId, this.score);
  final String classId;
  final double score;
}

/// What the system makes of a line the user typed.
class SmartSuggestion {
  const SmartSuggestion({
    required this.title,
    required this.body,
    required this.kindId,
    required this.kindConfidence,
    required this.classes,
    this.subclassParentId,
    this.place,
    this.links = const [],
    this.relatedNotes = const [],
    this.duplicateNotes = const [],
    this.eventAt,
    this.timeGiven = false,
    this.repeat = 'none',
    this.person,
  });

  /// The first line without the words that became a date, a repeat or a tag.
  final String title;
  final String body;
  final String kindId;

  /// 0..1: how sure the type is. Below about 0.5 it is only a guess.
  final double kindConfidence;

  /// Up to three classes, best first.
  final List<ClassGuess> classes;

  /// A matching parent with existing children, none of which fit this note.
  final String? subclassParentId;
  final String? place;
  final List<String> links;
  final List<Note> relatedNotes;
  final List<Note> duplicateNotes;
  final DateTime? eventAt;
  final bool timeGiven;
  final String repeat;

  /// From `@name`.
  final String? person;

  ClassGuess? get bestClass => classes.isEmpty ? null : classes.first;

  SmartSuggestion copyWith({
    List<Note>? relatedNotes,
    List<Note>? duplicateNotes,
  }) => SmartSuggestion(
    title: title,
    body: body,
    kindId: kindId,
    kindConfidence: kindConfidence,
    classes: classes,
    subclassParentId: subclassParentId,
    place: place,
    links: links,
    relatedNotes: relatedNotes ?? this.relatedNotes,
    duplicateNotes: duplicateNotes ?? this.duplicateNotes,
    eventAt: eventAt,
    timeGiven: timeGiven,
    repeat: repeat,
    person: person,
  );
}

/// What is known about the existing notes: which words belong to which class,
/// which types a class usually holds. Build it once when the editor opens and
/// reuse it for every keystroke.
class SmartIndex {
  SmartIndex(this.classes, Iterable<Note> notes) {
    final noteList = notes.toList(growable: false);
    this.notes = noteList;
    for (final c in classes) {
      names[c.id] = TextNorm.tokens(c.name).toSet();
      _terms[c.id] = {};
      kinds[c.id] = {};
    }
    final byId = {for (final c in classes) c.id: c};
    for (final c in classes) {
      var d = 0;
      var cur = c;
      while (cur.parentIds.isNotEmpty && d < 20) {
        final p = byId[cur.parentIds.first];
        if (p == null) break;
        cur = p;
        d++;
      }
      depth[c.id] = d;
    }
    final seen = <String, Set<String>>{};
    for (final n in noteList) {
      final cid = n.primaryClassId;
      final body = n.body.length > 160 ? n.body.substring(0, 160) : n.body;
      final words = TextNorm.tokens('${n.title} ${n.keywords} $body');
      _noteTerms[n.id] = words.toSet();
      if (cid == null || !_terms.containsKey(cid)) continue;
      final terms = _terms[cid]!;
      for (final w in words) {
        terms[w] = (terms[w] ?? 0) + 1;
        (seen[w] ??= {}).add(cid);
      }
      kinds[cid]![n.kind] = (kinds[cid]![n.kind] ?? 0) + 1;
      total[cid] = (total[cid] ?? 0) + 1;
    }
    for (final e in seen.entries) {
      classCount[e.key] = e.value.length;
    }
  }

  final List<NoteClass> classes;
  late final List<Note> notes;
  final names = <String, Set<String>>{};
  final depth = <String, int>{};
  final kinds = <String, Map<String, int>>{};
  final total = <String, int>{};
  final classCount = <String, int>{};
  final _terms = <String, Map<String, int>>{};
  final _noteTerms = <String, Set<String>>{};

  Map<String, int> termsOf(String classId) => _terms[classId] ?? const {};

  List<Note> similarNotes(String text, {int limit = 5}) {
    final query = TextNorm.tokens(text)
        .where((word) => word.length > 1 && !SmartAdd._stop.contains(word))
        .toSet();
    if (query.isEmpty) return const [];
    final scored = <(Note, double)>[];
    for (final note in notes) {
      final words = _noteTerms[note.id] ?? const <String>{};
      if (words.isEmpty) continue;
      final overlap = query.intersection(words).length;
      final exactTitle =
          TextNorm.normalize(note.title) == TextNorm.normalize(text);
      if (overlap == 0 && !exactTitle) continue;
      final score = exactTitle
          ? 1.0
          : overlap / math.sqrt(query.length * words.length);
      if (score >= .12) scored.add((note, score));
    }
    scored.sort((a, b) {
      final score = b.$2.compareTo(a.$2);
      return score != 0 ? score : b.$1.updatedAt.compareTo(a.$1.updatedAt);
    });
    return [for (final (note, _) in scored.take(limit)) note];
  }
}

class SmartAdd {
  static RegExp _re(String body) =>
      RegExp('(?<![\\p{L}\\p{N}])(?:$body)(?![\\p{L}\\p{N}])', unicode: true);

  static final _money = RegExp(
    r'\d[\d\s]*(?:[.,]\d+)?\s*(?:руб\p{L}*|₽|р\.|usd|eur|евро|долл\p{L}*|\$|€|zl|зл|злот\p{L}*)',
    unicode: true,
  );

  // kind, pattern, weight
  static final _rules = <(String, RegExp, double)>[
    (
      'task',
      _re(
        'купить|сделать|позвонить|написать|отправить|оплатить|записаться|забрать|подготовить|починить|сдать|заказать|проверить|напомнить|найти|разобрать|убрать|помыть|ответить|надо|нужно|не\\s+забыть|todo',
      ),
      2.5,
    ),
    (
      'meeting',
      _re(
        'встреч\\p{L}*|созвон\\p{L}*|митинг\\p{L}*|совещани\\p{L}*|собеседовани\\p{L}*|консультаци\\p{L}*',
      ),
      3,
    ),
    (
      'event',
      _re(
        'день\\s+рождения|годовщин\\p{L}*|юбилей|концерт\\p{L}*|вечеринк\\p{L}*|праздник\\p{L}*|экзамен\\p{L}*|зач[её]т\\p{L}*|свадьб\\p{L}*',
      ),
      2.8,
    ),
    ('habit', _re('привычк\\p{L}*|каждый\\s+день|ежедневно'), 2),
    ('goal', _re('цель|хочу\\s+(?:достичь|научиться|выучить)'), 2.8),
    ('project', _re('проект\\p{L}*'), 2),
    (
      'idea',
      _re(
        'идея|а\\s+что\\s+если|придумал\\p{L}*|можно\\s+(?:было\\s+бы\\s+)?сделать',
      ),
      3,
    ),
    ('decision', _re('решил\\p{L}*|решение|выбрал\\p{L}*|договорил\\p{L}*'), 3),
    (
      'access',
      _re(
        'пароль|логин|код\\s+(?:от|домофона|двери|замка)|домофон\\p{L}*|wi-?fi|вайфай|pin|пин-?код',
      ),
      3,
    ),
    ('recipe', _re('рецепт\\p{L}*|ингредиент\\p{L}*|запека\\p{L}*'), 3),
    ('list', _re('список|чек-?лист'), 3),
    ('book', _re('книг\\p{L}*|прочитать|читаю|автор'), 2.5),
    ('movie', _re('фильм\\p{L}*|сериал\\p{L}*|посмотреть'), 2.5),
    ('course', _re('курс\\p{L}*|лекци\\p{L}*|урок\\p{L}*|вебинар\\p{L}*'), 2),
    (
      'trip',
      _re(
        'поездк\\p{L}*|билет\\p{L}*|отел\\p{L}*|рейс\\p{L}*|перел[её]т\\p{L}*|путешестви\\p{L}*|виза',
      ),
      3,
    ),
    (
      'health',
      _re(
        'давлени\\p{L}*|пульс|температур\\p{L}*|сахар|анализ\\p{L}*|врач\\p{L}*|при[её]м\\p{L}*|лекарств\\p{L}*|таблетк\\p{L}*|болит|симптом\\p{L}*',
      ),
      3,
    ),
    ('person', _re('контакт\\p{L}*|телефон\\p{L}*|номер\\s+телефона'), 2.5),
    (
      'conversation',
      _re('разговор\\p{L}*|поговорил\\p{L}*|обсудил\\p{L}*'),
      2.5,
    ),
    ('gift', _re('подарок|подарки|подарить'), 3),
    ('journal', _re('дневник|настроени\\p{L}*'), 2),
    ('link', RegExp(r'https?://\S+|www\.\S+'), 4),
    (
      'snippet',
      RegExp(r'```|=>|\bdef\s|\bfunction\b|\bclass\s+\w+|[;{}]\s*$'),
      3,
    ),
  ];

  static const _stop = {
    'в',
    'во',
    'на',
    'и',
    'с',
    'со',
    'по',
    'для',
    'от',
    'до',
    'из',
    'за',
    'к',
    'о',
    'об',
    'у',
    'не',
    'что',
    'как',
    'это',
    'я',
    'мне',
    'надо',
    'нужно',
    'ли',
    'а',
    'но',
    'или',
    'же',
    'бы',
    'то',
    'так',
    'тоже',
    'ещё',
    'еще',
  };

  /// Reads one typed line (or several: the first is the title).
  static SmartSuggestion analyze(String text, SmartIndex index, DateTime now) {
    final trimmed = text.trim();
    final lines = trimmed.split('\n');
    var first = lines.first;
    final body = lines.length > 1 ? lines.sublist(1).join('\n').trim() : '';

    // quick symbols: #class @person !when
    String? tag, person, place;
    final links = <String>[];
    final linkRegex = RegExp(
      r'https?://[^\s<>"`]+|www\.[^\s<>"`]+',
      caseSensitive: false,
    );
    first = first.replaceAll(linkRegex, ' ');
    final placeMatch = RegExp(
      r'(?:📍|(?:место|адрес|place|location)\s*[:=]\s*)([^|;\n]+)',
      unicode: true,
      caseSensitive: false,
    ).firstMatch(first);
    if (placeMatch != null) {
      place = placeMatch.group(1)?.trim();
      first = first.replaceRange(placeMatch.start, placeMatch.end, ' ');
    }
    for (final match in linkRegex.allMatches(trimmed)) {
      final link = match.group(0)!.replaceAll(RegExp(r'[,.)\]}]+$'), '');
      if (link.isNotEmpty) links.add(link);
    }
    final tagM = RegExp(r'#([\p{L}\p{N}_-]+)', unicode: true).firstMatch(first);
    if (tagM != null) {
      tag = tagM.group(1);
      first = first.replaceFirst(tagM.group(0)!, ' ');
    }
    final perM = RegExp(r'@([\p{L}\p{N}_-]+)', unicode: true).firstMatch(first);
    if (perM != null) {
      person = perM.group(1);
      first = first.replaceFirst(perM.group(0)!, ' ');
    }
    first = first.replaceAll('!', ' ');

    final parsed = DateParser.parse(first, now);
    final title = _tidy(parsed.rest.isEmpty ? first.trim() : parsed.rest);
    final low = trimmed.toLowerCase();

    // type
    final scores = <String, double>{};
    void add(String k, double w) => scores[k] = (scores[k] ?? 0) + w;
    for (final (kind, rx, w) in _rules) {
      if (rx.hasMatch(low)) add(kind, w);
    }
    if (_money.hasMatch(low)) add('expense', 3.5);
    if (RegExp(
      r'(?<![\p{L}\p{N}])(?:потратил\p{L}*|заплатил\p{L}*|купил\p{L}*|оплатил\p{L}*)',
      unicode: true,
    ).hasMatch(low)) {
      add('expense', 1.5);
    }
    if (first.trim().endsWith('?')) add('question', 3);
    if (RegExp(r'^[«"“]').hasMatch(first.trim())) add('quote', 3);
    if (RegExp(r'(?:^|\n)\s*(?:[-•*]|\d+\.)\s+\S').hasMatch(trimmed) &&
        lines.length > 2)
      add('list', 2.5);
    final birthday = RegExp(
      r'день\s+рождения|(?<![\p{L}])др(?![\p{L}])|годовщин|юбилей',
      unicode: true,
    ).hasMatch(low);
    if (birthday) add('event', 1);
    final repeat = parsed.repeat == 'none' && parsed.at != null && birthday
        ? 'yearly'
        : parsed.repeat;
    if (parsed.at != null) {
      add('event', 1);
      add('task', .6);
    }
    if (parsed.repeat == 'daily' && !scores.containsKey('task'))
      add('habit', 1);
    if (scores.isEmpty) add('note', .5);

    final sorted = scores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    var kind = sorted.first.key;
    final totalScore = scores.values.fold<double>(
      0,
      (sum, value) => sum + value,
    );
    var conf = sorted.first.value / (totalScore + .5);

    // class
    final classes = _guessClasses(trimmed, parsed.rest, tag, kind, index);
    String? subclassParentId;
    for (final guess in classes) {
      if (guess.score < 1) continue;
      final parent = index.classes.firstWhere((c) => c.id == guess.classId);
      final children = index.classes
          .where((c) => c.parentIds.contains(guess.classId))
          .map((c) => c.id)
          .toSet();
      final canContainSubclass =
          parent.parentIds.isEmpty || children.isNotEmpty;
      // The note-kind prior alone should not count as a fitting subclass.
      if (canContainSubclass &&
          !classes.any(
            (candidate) =>
                children.contains(candidate.classId) && candidate.score >= 1,
          )) {
        subclassParentId = guess.classId;
        break;
      }
    }
    final top = classes.isEmpty
        ? null
        : index.classes.firstWhere((c) => c.id == classes.first.classId);
    if (conf < .6 && top != null) {
      if (top.defaultKind != null && NoteKinds.exists(top.defaultKind!)) {
        kind = top.defaultKind!;
        conf = math.max(conf, .55);
      } else {
        final counts = index.kinds[top.id] ?? const <String, int>{};
        final learned = counts.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        final total = index.total[top.id] ?? 0;
        if (total >= 2 &&
            learned.isNotEmpty &&
            learned.first.value / total >= .7) {
          kind = learned.first.key;
          conf = math.max(conf, learned.first.value / total * .6);
        }
      }
    }
    final related = index.similarNotes(title.isEmpty ? trimmed : title);
    final normalizedTitle = TextNorm.normalize(title);
    final duplicates = [
      for (final note in related)
        if (TextNorm.normalize(note.title) == normalizedTitle ||
            _similarity(index, note, title) >= .78)
          note,
    ];
    final duplicateIds = {for (final note in duplicates) note.id};

    return SmartSuggestion(
      title: title,
      body: body,
      kindId: kind,
      kindConfidence: conf,
      classes: classes,
      subclassParentId: subclassParentId,
      place: place,
      links: links,
      duplicateNotes: duplicates,
      relatedNotes: [
        for (final note in related)
          if (!duplicateIds.contains(note.id)) note,
      ],
      eventAt: parsed.at,
      timeGiven: parsed.timeGiven,
      repeat: repeat,
      person: person,
    );
  }

  static double _similarity(SmartIndex index, Note note, String text) {
    final query = TextNorm.tokens(
      text,
    ).where((word) => word.length > 1 && !_stop.contains(word)).toSet();
    final words = index._noteTerms[note.id] ?? const <String>{};
    if (query.isEmpty || words.isEmpty) return 0;
    return query.intersection(words).length /
        math.sqrt(query.length * words.length);
  }

  static List<ClassGuess> _guessClasses(
    String text,
    String cleaned,
    String? tag,
    String kind,
    SmartIndex index,
  ) {
    final words = [
      for (final w in TextNorm.tokens('$cleaned\n$text'))
        if (!_stop.contains(w) && w.length > 1) w,
    ].toSet();
    final tagStems = tag == null ? const <String>[] : TextNorm.tokens(tag);
    final n = index.classes.length;
    final out = <ClassGuess>[];
    for (final c in index.classes) {
      var s = 0.0;
      final terms = index.termsOf(c.id);
      for (final w in words) {
        final cnt = terms[w];
        if (cnt != null) {
          final idf = math.log(1 + n / (index.classCount[w] ?? 1));
          s += idf * (1 + math.log(cnt));
        }
        if (index.names[c.id]!.contains(w)) s += 3;
      }
      s /= math.sqrt(words.length + 1);
      final total = index.total[c.id] ?? 0;
      if (total > 0) s += .5 * ((index.kinds[c.id]![kind] ?? 0) / total);
      if (c.defaultKind == kind) s += 1.2;
      if (tagStems.isNotEmpty &&
          tagStems.every(
            (t) => index.names[c.id]!.any(
              (x) => x.startsWith(t) || t.startsWith(x),
            ),
          ))
        s += 10;
      if (s > .35)
        out.add(ClassGuess(c.id, s + .05 * (index.depth[c.id] ?? 0)));
    }
    out.sort((a, b) => b.score.compareTo(a.score));
    return out.take(3).toList();
  }

  static String _tidy(String t) {
    var s = t.trim().replaceAll(RegExp(r'\s+'), ' ');
    s = s.replaceAll(RegExp(r'^[,.;:\-–—\s]+|[,;:\-–—\s]+$'), '');
    if (s.isEmpty) return s;
    return s[0].toUpperCase() + s.substring(1);
  }
}
