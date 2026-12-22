// Words and small calculations for the round recap screen. Plain Dart, no Flutter, so it is unit tested. The server
// decides every number in the recap documents (functions/src/recapRules.ts); this only turns them into sentences.

import 'leaderboard_model.dart' show toParText;
import 'skins_model.dart' show money;

/// A round has a recap once it has ended.
bool recapReady(Map<String, dynamic> round) => round['status'] == 'finalized';

String _plural(num n, String one, String many) => n == 1 ? one : many;

/// "4", "4 and 12", "4, 12 and 16".
String listWords(List<String> items) {
  if (items.isEmpty) return '';
  if (items.length == 1) return items.first;
  return '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}';
}

/// "hole 4", "holes 4 and 12".
String holesWords(Iterable<num> holes) {
  final list = [for (final h in holes) '${h.toInt()}'];
  return list.length == 1 ? 'hole ${list.first}' : 'holes ${listWords(list)}';
}

/// An average to par with up to two decimals and no trailing zeros: "+0.4", "-1.25", "E".
String averageToPar(num? value) {
  if (value == null) return '-';
  if (value == 0) return 'E';
  var text = value.abs().toStringAsFixed(2);
  if (text.contains('.')) text = text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return value > 0 ? '+$text' : '-$text';
}

/// "Gross: Jake, 74 (+2), by 3 strokes" or "Net: Jake and Sam tied, 70 (-2)". Null when nobody is ranked.
String? winnerLine(Object? winner, String label, String Function(String id) name) {
  if (winner is! Map) return null;
  final ids = [for (final id in (winner['playerIds'] as List?) ?? const []) '$id'];
  if (ids.isEmpty) return null;
  final names = listWords([for (final id in ids) name(id)]);
  final total = winner['total'];
  final toPar = (winner['toPar'] as num?)?.toInt();
  final margin = (winner['margin'] as num?)?.toInt();
  final score = '$total (${toParText(toPar)})';
  if (ids.length > 1) return '$label: $names tied, $score';
  return '$label: $names, $score${margin != null && margin > 0 ? ', by $margin ${_plural(margin, 'stroke', 'strokes')}' : ''}';
}

/// "Toughest: hole 4. Easiest: holes 9 and 13." Empty when the holes could not be told apart.
String hardestEasiest(Map<String, dynamic> field) {
  final tough = [for (final h in (field['toughest'] as List?) ?? const []) h as num];
  final easy = [for (final h in (field['easiest'] as List?) ?? const []) h as num];
  return [
    if (tough.isNotEmpty) 'Toughest: ${holesWords(tough)}.',
    if (easy.isNotEmpty) 'Easiest: ${holesWords(easy)}.',
  ].join(' ');
}

/// "Front half averaged +0.8 to par, back half +1.2."
String halvesLine(Map<String, dynamic> field) {
  final front = field['front'] as num?;
  final back = field['back'] as num?;
  if (front == null && back == null) return '';
  if (front == null || back == null) return 'The field averaged ${averageToPar(front ?? back)} to par.';
  return 'Front half averaged ${averageToPar(front)} to par, back half ${averageToPar(back)}.';
}

/// "1 eagle or better · 12 birdies · 80 pars · 50 bogeys · 11 doubles or worse".
String countsLine(Object? counts) {
  if (counts is! Map) return '';
  int n(String key) => (counts[key] as num?)?.toInt() ?? 0;
  return [
    '${n('eagle')} ${_plural(n('eagle'), 'eagle or better', 'eagles or better')}',
    '${n('birdie')} ${_plural(n('birdie'), 'birdie', 'birdies')}',
    '${n('par')} ${_plural(n('par'), 'par', 'pars')}',
    '${n('bogey')} ${_plural(n('bogey'), 'bogey', 'bogeys')}',
    '${n('double')} ${_plural(n('double'), 'double or worse', 'doubles or worse')}',
  ].join(' · ');
}

/// "Jake birdied hole 3 (3 on a par 4)" for one entry of the field highlights.
String highlightLine(Map h, String Function(String id) name) {
  final what = h['bucket'] == 'eagle' ? 'made an eagle or better on' : 'birdied';
  return '${name('${h['playerId']}')} $what hole ${h['hole']} (${h['strokes']} on a par ${h['par']})';
}

/// The players who made the best or worst score on a hole: "Jake, Sam" or "Jake, Sam and 2 more".
String listedPlayers(Object? listed, String Function(String id) name) {
  if (listed is! Map) return '-';
  final names = [for (final id in (listed['playerIds'] as List?) ?? const []) name('$id')];
  final more = (listed['more'] as num?)?.toInt() ?? 0;
  if (names.isEmpty) return '-';
  return more > 0 ? '${names.join(', ')} and $more more' : listWords(names);
}

/// A player's score on a hole against everyone else's average: negative is better. "0.7 better", "1.3 worse", "level".
String vsFieldWords(num? value) {
  if (value == null) return '-';
  if (value == 0) return 'level';
  var text = value.abs().toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  if (text.isEmpty) text = '0';
  return value < 0 ? '$text better' : '$text worse';
}

/// "Best hole: 7 (birdie), 0.9 better than the field." for the personal recap's best and worst hole.
String bestWorstLine(String label, Object? hole) {
  if (hole is! Map) return '';
  final toPar = (hole['toPar'] as num?)?.toInt() ?? 0;
  final how = toPar <= -2 ? 'eagle or better' : toPar == -1 ? 'birdie' : toPar == 0 ? 'par' : toPar == 1 ? 'bogey' : toPar == 2 ? 'double bogey' : '+$toPar';
  final vs = hole['vsField'] as num?;
  final field = vs == null || vs == 0 ? '' : ', ${vsFieldWords(vs)} than the field';
  return '$label: hole ${hole['hole']} ($how)$field.';
}

/// One half of a personal round: "Front: 41 (+5)" and null when the player has none of those holes.
String? halfLine(String label, Object? half) {
  if (half is! Map) return null;
  return '$label: ${half['strokes']} (${toParText((half['toPar'] as num?)?.toInt())}) over ${half['holes']} ${_plural((half['holes'] as num?) ?? 0, 'hole', 'holes')}';
}

/// "Gross 78 (+6), 5th" or "Net 70 (-2), tied 1st"; null when the player has no number there.
String? resultLine(String label, Object? view) {
  if (view is! Map) return null;
  final rank = (view['rank'] as num?)?.toInt();
  final place = rank == null ? '' : ', ${view['tied'] == true ? 'tied ' : ''}${ordinal(rank)}';
  return '$label ${view['total']} (${toParText((view['toPar'] as num?)?.toInt())})$place';
}

String ordinal(int n) {
  final mod100 = n % 100;
  if (mod100 >= 11 && mod100 <= 13) return '${n}th';
  return '$n${switch (n % 10) { 1 => 'st', 2 => 'nd', 3 => 'rd', _ => 'th' }}';
}

/// What the skins recap says in one paragraph: "12 skins. Jake won 5, Sam 4. Biggest: hole 9, Jake, 3 skins."
String skinsSummary(Map<String, dynamic> skins, String Function(String id) name) {
  final total = (skins['totalSkins'] as num?)?.toInt() ?? 0;
  if (total == 0) return 'No skins were won.';
  final standings = [
    for (final s in (skins['standings'] as List?) ?? const []) '${name('${(s as Map)['playerId']}')} ${s['skins']}',
  ];
  final biggest = skins['biggest'];
  return [
    '$total ${_plural(total, 'skin', 'skins')} won: ${listWords(standings)}.',
    if (biggest is Map) 'Biggest: hole ${biggest['hole']}, ${name('${biggest['playerId']}')}, ${biggest['skins']} skins.',
    if (((skins['deadCarry'] as num?) ?? 0) > 0) '${skins['deadCarry']} ${_plural(skins['deadCarry'] as num, 'skin was', 'skins were')} still carried after the last hole, so nobody got ${skins['deadCarry'] == 1 ? 'it' : 'them'}.',
  ].join(' ');
}

/// Each player's skins money, most first: "Jake +$25", "Sam -$10".
List<String> skinsMoneyLines(Map<String, dynamic> moneyDoc, String Function(String id) name) {
  final players = [for (final p in (moneyDoc['players'] as List?) ?? const []) Map<String, dynamic>.from(p as Map)]
    ..sort((a, b) => ((b['netCents'] as num?) ?? 0).compareTo((a['netCents'] as num?) ?? 0));
  return [
    for (final p in players)
      '${name('${p['playerId']}')} ${money(p['netCents'] as num?, signed: true)}',
  ];
}
