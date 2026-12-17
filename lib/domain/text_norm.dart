/// Light text normalisation for search in Russian, Polish and English.
///
/// This is not a full morphological analyser. It lower-cases, folds ё, й and
/// Polish diacritics, and cuts the most common inflection endings, so that
/// "домофону", "домофона" and "домофон" all become "домофон". The same function
/// is applied to the text that is indexed and to the query, so both sides always
/// agree, and a typed prefix still matches (the index is searched by prefix).
class TextNorm {
  static const _fold = {
    'ё': 'е', 'й': 'и',
    'ą': 'a', 'ć': 'c', 'ę': 'e', 'ł': 'l', 'ń': 'n', 'ó': 'o', 'ś': 's', 'ź': 'z', 'ż': 'z',
  };

  // Longest endings first. Endings are written after folding (й became и).
  static const _ru = [
    'ами', 'ями', 'ого', 'его', 'ому', 'ему', 'ыми', 'ими', 'иям', 'иях',
    'ов', 'ев', 'ом', 'ем', 'ах', 'ях', 'ам', 'ям', 'ию', 'ия', 'ья', 'ью', 'ии',
    'ую', 'юю', 'ая', 'яя', 'ое', 'ее', 'ые', 'ие', 'ых', 'их', 'ыи', 'ои', 'еи',
    'а', 'я', 'у', 'ю', 'о', 'е', 'ы', 'и', 'ь',
  ];
  static const _latin = [
    'ami', 'ach', 'owi', 'ego', 'emu', 'ymi', 'imi', 'ych', 'ich',
    'om', 'ie', 'ia', 'ii', 'ow', 'ej', 'ym', 'im', 'es', 'ed',
    'a', 'e', 'y', 'i', 'u', 'o', 's',
  ];
  static final _cyr = RegExp(r'[а-я]');
  static final _split = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  /// Lower case, folded, letters and digits separated by single spaces.
  static String normalize(String s) {
    final b = StringBuffer();
    for (final r in s.toLowerCase().runes) {
      final ch = String.fromCharCode(r);
      b.write(_fold[ch] ?? ch);
    }
    return b.toString().replaceAll(_split, ' ').trim();
  }

  /// Cuts one inflection ending, keeping at least three letters.
  static String stem(String w) {
    final endings = _cyr.hasMatch(w) ? _ru : _latin;
    for (final e in endings) {
      if (w.length - e.length >= 3 && w.endsWith(e)) return w.substring(0, w.length - e.length);
    }
    return w;
  }

  static List<String> tokens(String s) {
    final n = normalize(s);
    if (n.isEmpty) return const [];
    return [for (final w in n.split(' ')) if (w.isNotEmpty) stem(w)];
  }

  /// The text to put into the full-text index.
  static String indexText(String s) => tokens(s).join(' ');

  /// Edit distance (insert, delete, replace, swap of neighbours), or [max] + 1
  /// as soon as it is certain to be larger than [max].
  static int distance(String a, String b, int max) {
    if ((a.length - b.length).abs() > max) return max + 1;
    var prev2 = List<int>.filled(b.length + 1, 0);
    var prev = List<int>.generate(b.length + 1, (j) => j);
    for (var i = 1; i <= a.length; i++) {
      final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
      var rowMin = cur[0];
      for (var j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        var v = prev[j - 1] + cost;
        if (prev[j] + 1 < v) v = prev[j] + 1;
        if (cur[j - 1] + 1 < v) v = cur[j - 1] + 1;
        if (i > 1 && j > 1 && a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) && a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1)) {
          if (prev2[j - 2] + 1 < v) v = prev2[j - 2] + 1;
        }
        cur[j] = v;
        if (v < rowMin) rowMin = v;
      }
      if (rowMin > max) return max + 1;
      prev2 = prev;
      prev = cur;
    }
    return prev[b.length];
  }

  /// How many typos a query word may have: none for short words, one for
  /// medium, two for long ones.
  static int allowedTypos(String w) => w.length < 4 ? 0 : (w.length < 7 ? 1 : 2);

  /// Score of a document against the query words, or null when some word
  /// matches nothing. Lower is better; a prefix match costs 0.
  static int? fuzzyScore(List<String> query, Iterable<String> doc) {
    var total = 0;
    for (final q in query) {
      final allow = allowedTypos(q);
      int? best;
      for (final w in doc) {
        if (w.startsWith(q)) {
          best = 0;
          break;
        }
        final d = distance(q, w.length > q.length + 1 ? w.substring(0, q.length + 1) : w, allow);
        if (d <= allow && (best == null || d < best)) best = d;
      }
      if (best == null) return null;
      total += best;
    }
    return total;
  }
}
