// Which heading a tournament sits under on the home screen, and how its dates read. Plain Dart so it is unit tested.

enum TournamentBucket { inPlay, settingUp, past }

/// Not started yet -> setting up. Started -> in play, until its end date has passed (then it is a past one). A started
/// tournament with no end date stays in play.
TournamentBucket bucketOf(Map<String, dynamic> data, String today) {
  if (data['startedAt'] == null) return TournamentBucket.settingUp;
  final end = data['endDate'];
  if (end is String && end.isNotEmpty && end.compareTo(today) < 0) return TournamentBucket.past;
  return TournamentBucket.inPlay;
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

DateTime? _parse(Object? value) {
  if (value is! String) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value.trim());
  if (m == null) return null;
  return DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
}

/// "Jan 2–5", "Dec 30 – Jan 2", "Jan 2", or '' when there are no dates.
String datesLine(Object? start, Object? end) {
  final s = _parse(start);
  final e = _parse(end);
  if (s == null && e == null) return '';
  if (s == null) return 'until ${_md(e!)}';
  if (e == null || (e.year == s.year && e.month == s.month && e.day == s.day)) return _md(s);
  if (s.year == e.year && s.month == e.month) return '${_md(s)}–${e.day}';
  return '${_md(s)} – ${_md(e)}';
}

String _md(DateTime d) => '${_months[d.month - 1]} ${d.day}';

/// "Fri, Jan 2" for a date box.
String pickedDay(String? iso) {
  final d = _parse(iso);
  if (d == null) return '';
  return '${_weekdays[d.weekday - 1]}, ${_md(d)}';
}

/// "4 days" between two dates (both days count), or null when either is missing or the order is wrong.
String? daysLine(String? start, String? end) {
  final s = _parse(start);
  final e = _parse(end);
  if (s == null || e == null || e.isBefore(s)) return null;
  // Whole days between the two midnights (DateTime.difference would be off by an hour across daylight saving).
  final n = DateTime.utc(e.year, e.month, e.day).difference(DateTime.utc(s.year, s.month, s.day)).inDays + 1;
  return n == 1 ? '1 day' : '$n days';
}

/// The date a new round should start with: the first day of the tournament that has no round yet (so adding Round 1, 2, 3
/// walks down the days), or the last day once every day has one. '' when the tournament has no dates.
String suggestRoundDate(String? start, String? end, Iterable<String> roundDates) {
  final s = _parse(start);
  if (s == null) return '';
  final e0 = _parse(end);
  final e = (e0 == null || e0.isBefore(s)) ? s : e0;
  final taken = roundDates.toSet();
  String fmt(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  for (var d = s; !d.isAfter(e); d = DateTime(d.year, d.month, d.day + 1)) {
    if (!taken.contains(fmt(d))) return fmt(d);
  }
  return fmt(e);
}
