// The plain words the match play screens show. No Firebase and no widgets, so they are unit-tested.
// The server decides everything (functions/src/matchRules.ts); this only turns its documents into sentences.

/// What the organizer set for a round (the round document's `match` field).
class MatchSetup {
  const MatchSetup({required this.enabled, required this.net, required this.three, required this.front, required this.back, required this.total, this.stakeCents = 0});

  // What each player puts on every point of every settled part, in cents; 0 means no money.
  final int stakeCents;

  final bool enabled;
  final bool net;
  // false: one point for the whole match. true: front nine, back nine and the whole round, each its own match.
  final bool three;
  final num front;
  final num back;
  final num total;
}

MatchSetup matchSetupOf(Map<String, dynamic>? round) {
  final raw = round?['match'];
  final m = raw is Map ? raw : const {};
  final values = m['values'] is Map ? m['values'] as Map : const {};
  num value(Object? v) => v is num ? v : 1;
  return MatchSetup(
    enabled: m['enabled'] == true,
    net: m['scoring'] != 'gross',
    three: m['pointsMode'] == 'three',
    front: value(values['front']),
    back: value(values['back']),
    total: value(values['total']),
    stakeCents: m['stakeCents'] is num ? (m['stakeCents'] as num).round() : 0,
  );
}

bool matchEnabled(Map<String, dynamic>? round) => matchSetupOf(round).enabled;

/// "1", "½", "1½", "2.5": a point value as people say it.
String pointsText(num points) {
  final whole = points.truncate();
  final half = points - whole == 0.5;
  if (points == whole) return '$whole';
  if (half) return whole == 0 ? '½' : '$whole½';
  return points.toString();
}

/// "\$5" or "\$2.50" for an amount in cents.
String stakeText(int cents) => cents % 100 == 0 ? '\$${cents ~/ 100}' : '\$${(cents / 100).toStringAsFixed(2)}';

/// Dollars typed for the stake as cents: an empty box is 0 (no money), anything else must be 1 cent to \$1000.
int? parseStakeCents(String text) {
  final clean = text.trim().replaceFirst('\$', '');
  if (clean.isEmpty) return 0;
  if (!RegExp(r'^\d{1,6}(\.\d{1,2})?$').hasMatch(clean)) return null;
  final cents = (double.parse(clean) * 100).round();
  return cents >= 1 && cents <= 10000000 ? cents : null;
}

/// "Net · front, back and whole round, 1 point each", then "· \$5 a point from each player" when there is a stake.
String setupLine(MatchSetup s, {bool showMoney = true}) {
  final line = _setupLine(s);
  return showMoney && s.enabled && s.stakeCents > 0 ? '$line · ${stakeText(s.stakeCents)} a point from each player' : line;
}

String _setupLine(MatchSetup s) {
  if (!s.enabled) return 'Match play is off.';
  final how = s.net ? 'Net' : 'Gross';
  if (!s.three) return '$how · one point for the match${s.total == 1 ? '' : ' (worth ${pointsText(s.total)})'}';
  if (s.front == s.back && s.back == s.total) return '$how · front nine, back nine and whole round, ${pointsText(s.total)} ${s.total == 1 ? 'point' : 'points'} each';
  return '$how · front nine ${pointsText(s.front)}, back nine ${pointsText(s.back)}, whole round ${pointsText(s.total)}';
}

String partName(String key, {bool three = true}) {
  switch (key) {
    case 'front':
      return 'Front nine';
    case 'back':
      return 'Back nine';
    default:
      return three ? 'Whole round' : 'Match';
  }
}

String sideText(List<String> names) => names.join(' & ');

/// "Alex v Sam", "Alex & Dana v Sam & Jo".
String matchTitle(List<String> a, List<String> b) => '${sideText(a)} v ${sideText(b)}';

String decisionLabel(String decision) {
  switch (decision) {
    case 'leader':
      return 'The point goes to the leader';
    case 'halve':
      return 'Split the point';
    default:
      return 'Drop it (nobody gets it)';
  }
}

String decisionShort(String decision) {
  switch (decision) {
    case 'leader':
      return 'point to the leader';
    case 'halve':
      return 'point split';
    default:
      return 'dropped';
  }
}

/// Where one part of a match stands, in a sentence. [a] and [b] name the two sides.
String segmentLine(Map<String, dynamic> segment, String a, String b) {
  final thru = (segment['thru'] as num?)?.toInt() ?? 0;
  final length = (segment['holes'] as List?)?.length ?? 0;
  final lead = (segment['lead'] as num?)?.toInt() ?? 0;
  final leader = segment['leader'];
  final leaderName = leader == 0 ? a : (leader == 1 ? b : null);
  final margin = segment['margin'];
  String line;
  switch (segment['state']) {
    case 'notStarted':
      return 'Not started';
    case 'inProgress':
      line = leaderName == null ? 'All square thru $thru' : '$leaderName $lead UP thru $thru';
      if (segment['dormie'] == true) line += ' (dormie)';
      return line;
    case 'won':
      return '$leaderName won $margin';
    case 'halved':
      return 'Halved';
    default:
      line = 'Unfinished after $thru of $length holes: ${leaderName == null ? 'all square' : '$leaderName $lead UP'}';
      final decision = segment['decision'];
      if (decision is String) return '$line. ${decisionShort(decision)[0].toUpperCase()}${decisionShort(decision).substring(1)}.';
      return '$line. Waiting for the organizer to decide.';
  }
}

/// "Alex 1, Sam 0" once a part is settled; null while it is still being played.
String? segmentPoints(Map<String, dynamic> segment, String a, String b) {
  final points = segment['points'];
  if (points is! List || points.length != 2) return null;
  return '$a ${pointsText(points[0] as num)}, $b ${pointsText(points[1] as num)}';
}

/// The strokes the match gives, when anybody gets any: "Sam gets 3 strokes". Players of one side who get the same number
/// (a one-ball match, where the strokes belong to the side) read as one: "Sam & Jake get 3 strokes".
String? strokesLine(Map<String, dynamic> result, String Function(String id) name, {List<List<String>> sides = const []}) {
  final strokes = result['strokes'];
  if (strokes is! Map) return null;
  final left = {for (final e in strokes.entries) if ((e.value as num) > 0) '${e.key}': (e.value as num).toInt()};
  final parts = <String>[];
  String strokeWord(int n) => n == 1 ? 'stroke' : 'strokes';
  for (final side in sides) {
    final members = [for (final id in side) if (left.containsKey(id)) id];
    if (side.length > 1 && members.length == side.length && members.map((id) => left[id]).toSet().length == 1) {
      final n = left[members.first]!;
      parts.add('${sideText([for (final id in members) name(id)])} get $n ${strokeWord(n)}');
      for (final id in members) {
        left.remove(id);
      }
    }
  }
  for (final e in left.entries) {
    parts.add('${name(e.key)} gets ${e.value} ${strokeWord(e.value)}');
  }
  parts.sort();
  return parts.isEmpty ? null : parts.join(', ');
}

/// Conceded holes of a match result: [{hole, side}], in play order.
List<Map<String, int>> concededHoles(Map<String, dynamic> result) => [
  for (final h in (result['holes'] as List?) ?? const [])
    if (h is Map && h['conceded'] is num) {'hole': (h['hole'] as num).toInt(), 'side': (h['conceded'] as num).toInt()},
];

/// The parts the server says need a decision, from a refused endRound's error details. Empty for any other error.
List<Map<String, dynamic>> matchPendingFrom(Object? details) {
  if (details is! Map) return const [];
  final pending = details['matchPending'];
  if (pending is! List) return const [];
  return [for (final p in pending) if (p is Map) Map<String, dynamic>.from(p)];
}

/// One pending part as a sentence for the end-of-round dialog.
String pendingLine(Map<String, dynamic> part, String Function(String id) name, {bool three = true}) {
  List<String> side(int i) => [for (final id in ((part['sides'] as List)[i] as Map)['playerIds'] as List) name('$id')];
  final a = sideText(side(0));
  final b = sideText(side(1));
  final thru = (part['thru'] as num?)?.toInt() ?? 0;
  final of = (part['of'] as num?)?.toInt() ?? 0;
  final lead = (part['lead'] as num?)?.toInt() ?? 0;
  final leader = part['leader'];
  final who = leader == 0 ? a : (leader == 1 ? b : null);
  final state = who == null ? 'all square' : '$who $lead UP';
  final played = thru == 0 ? 'not started' : 'after $thru of $of holes, $state';
  return '${matchTitle(side(0), side(1))}, ${partName('${part['part']}', three: three).toLowerCase()}: $played';
}
