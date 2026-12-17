/// Small text helpers for dates, shared by the screens.
const _months = ['янв', 'фев', 'мар', 'апр', 'мая', 'июн', 'июл', 'авг', 'сен', 'окт', 'ноя', 'дек'];

String two(int n) => n.toString().padLeft(2, '0');

/// "16 дек", with the year when it is not the current one.
String fmtDay(DateTime d, [DateTime? now]) {
  final y = (now ?? DateTime.now()).year;
  return '${d.day} ${_months[d.month - 1]}${d.year == y ? '' : ' ${d.year}'}';
}

/// "16 дек, 09:00"
String fmtDateTime(DateTime d, [DateTime? now]) => '${fmtDay(d, now)}, ${two(d.hour)}:${two(d.minute)}';

/// "сегодня", "завтра", "вчера" or "через 5 дн." / "5 дн. назад".
String relativeDay(DateTime d, [DateTime? now]) {
  final n = now ?? DateTime.now();
  final diff = DateTime(d.year, d.month, d.day).difference(DateTime(n.year, n.month, n.day)).inDays;
  if (diff == 0) return 'сегодня';
  if (diff == 1) return 'завтра';
  if (diff == -1) return 'вчера';
  return diff > 0 ? 'через $diff дн.' : '${-diff} дн. назад';
}
