import 'match_model.dart' show pointsText;

// The plain words the team competition screens show. No Firebase and no widgets, so they are unit-tested. The server
// decides everything (functions/src/teamRules.ts, teamPoints.ts); this only turns its documents into sentences.

class TeamRow {
  const TeamRow({required this.teamId, required this.name, required this.color, required this.points, required this.projected, required this.remaining});

  final String teamId;
  final String name;
  final String? color;
  final num points;
  final num projected;
  final num remaining;
}

/// The tournament's team standings document: whether it is on, and the teams in order.
class TeamBoard {
  const TeamBoard({required this.enabled, required this.provisional, required this.tied, required this.rows, this.banner});

  // The latest cup announcement (dormant, won or level) while it still stands: the announcement's own data plus its `kind`.
  final Map<String, dynamic>? banner;
  final bool enabled;
  final bool provisional;
  final bool tied;
  final List<TeamRow> rows;

  static const off = TeamBoard(enabled: false, provisional: true, tied: false, rows: []);
}

TeamBoard teamBoardOf(Map<String, dynamic>? doc) {
  if (doc == null || doc['enabled'] != true) return TeamBoard.off;
  num n(Object? v) => v is num ? v : 0;
  final cup = doc['cup'];
  final banner = cup is Map && cup['banner'] is Map ? Map<String, dynamic>.from(cup['banner'] as Map) : null;
  return TeamBoard(
    banner: banner,
    enabled: true,
    provisional: doc['provisional'] != false,
    tied: doc['tied'] == true,
    rows: [
      for (final t in (doc['teams'] as List?) ?? const [])
        TeamRow(
          teamId: '${(t as Map)['teamId']}',
          name: '${t['name'] ?? t['teamId']}',
          color: t['color'] as String?,
          points: n(t['points']),
          projected: n(t['projected']),
          remaining: n(t['remaining']),
        ),
    ],
  );
}

/// "Aces lead 7½ to 4½", "Tied at 6", "Aces 7½, Birdies 4½, Cobras 3" for three or more.
String standingLine(TeamBoard board) {
  final rows = board.rows;
  if (rows.isEmpty) return 'No points yet.';
  if (rows.every((r) => r.points == 0 && r.projected == 0)) return 'No points yet.';
  final first = rows.first;
  if (rows.length == 2) {
    final second = rows[1];
    if (first.points == second.points) return 'Tied at ${pointsText(first.points)}';
    return '${first.name} ${board.provisional ? 'lead' : 'won'} ${pointsText(first.points)} to ${pointsText(second.points)}';
  }
  final all = rows.map((r) => '${r.name} ${pointsText(r.points)}').join(', ');
  return board.tied ? 'Tied for the lead: $all' : all;
}

/// "7 points still to play" for the whole event, when anything is left; null otherwise.
String? toPlayLine(TeamBoard board) {
  if (board.rows.isEmpty) return null;
  final left = board.rows.map((r) => r.remaining).reduce((a, b) => a > b ? a : b);
  if (left <= 0) return null;
  return '${pointsText(left)} ${left == 1 ? 'point' : 'points'} still to play';
}

/// Where a round's team points come from, as the round card says it.
String sourceOf(Map<String, dynamic>? round) {
  final raw = round?['teamPoints'];
  final source = raw is Map ? raw['source'] : null;
  if (source == 'match' || source == 'aggregate' || source == 'none') return '$source';
  return (round?['match'] is Map && (round!['match'] as Map)['enabled'] == true) ? 'match' : 'none';
}

class AggregateSetup {
  const AggregateSetup({required this.count, required this.net, required this.places, this.stableford = false});

  final int count;
  final bool net;
  // The teams add up the round's Stableford totals (highest wins) instead of stroke play scores to par (lowest wins).
  final bool stableford;
  final List<num> places;
}

AggregateSetup aggregateSetupOf(Map<String, dynamic>? round) {
  final raw = round?['teamPoints'];
  final agg = raw is Map && raw['aggregate'] is Map ? raw['aggregate'] as Map : const {};
  final places = agg['places'];
  return AggregateSetup(
    count: agg['count'] is num ? (agg['count'] as num).toInt() : 4,
    net: agg['scoring'] != 'gross',
    stableford: agg['format'] == 'stableford',
    places: places is List && places.isNotEmpty ? [for (final p in places) p as num] : const [1],
  );
}

/// What to start the "how many of a team's scores count" box at when the round has not set one: the size of the smallest team,
/// so no team is charged a missing player's worst score. Teams with nobody on them are ignored; 4 when there is nothing to go on.
int defaultTeamCount(Iterable<int> teamSizes) {
  final sizes = teamSizes.where((n) => n > 0);
  if (sizes.isEmpty) return 4;
  return sizes.reduce((a, b) => a < b ? a : b).clamp(1, 12);
}

String placesText(List<num> places) => places.map(pointsText).join(', ');

/// "2, 1" or "2 1" into places; null when it is not a sensible list (1 to 8 numbers, halves only, never going up).
List<double>? parsePlaces(String text) {
  final parts = text.split(RegExp(r'[,\s]+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty || parts.length > 8) return null;
  final out = <double>[];
  for (final p in parts) {
    final v = double.tryParse(p.replaceAll('½', '.5'));
    if (v == null || v < 0 || v > 10 || v * 2 != (v * 2).roundToDouble()) return null;
    if (out.isNotEmpty && v > out.last) return null;
    out.add(v);
  }
  return out;
}

String _ordinal(int i) => const ['1st', '2nd', '3rd', '4th', '5th', '6th', '7th', '8th'][i];

/// "Best 4 net scores of each team; 1st place 2, 2nd place 1".
String aggregateLine(AggregateSetup a) {
  final pay = a.places.length == 1
      ? '1st place gets ${pointsText(a.places.first)}'
      : [for (var i = 0; i < a.places.length; i++) '${_ordinal(i)} ${pointsText(a.places[i])}'].join(', ');
  if (a.stableford) return "Each team's best ${a.count} Stableford ${a.count == 1 ? 'total' : 'totals'} added up, highest wins. $pay.";
  return "Each team's best ${a.count} ${a.net ? 'net' : 'gross'} ${a.count == 1 ? 'score' : 'scores'} added up, lowest wins. $pay.";
}

/// The line under "Team points" on a round card.
String sourceLine(Map<String, dynamic>? round) {
  switch (sourceOf(round)) {
    case 'match':
      return 'Counted from the matches: each part goes to the team of the side that wins it.';
    case 'aggregate':
      return aggregateLine(aggregateSetupOf(round));
    default:
      return 'This round does not count for the teams.';
  }
}

String problemText(String? problem) {
  switch (problem) {
    case 'sameTeam':
      return 'both sides are on the same team, so it counts for nobody';
    case 'mixedSide':
      return 'a side has players from different teams, so it counts for nobody';
    case 'noTeam':
      return 'a player has no team, so it counts for nobody';
    default:
      return '';
  }
}

/// "Aces 2, Birdies 1½" from a round's totals map, in the order given by [order] (the tournament's team order).
String roundTotalsLine(Map<String, dynamic>? totals, List<TeamRow> order, {bool projected = false}) {
  if (totals == null) return '';
  return [
    for (final t in order)
      if (totals[t.teamId] is Map) '${t.name} ${pointsText((totals[t.teamId] as Map)[projected ? 'projected' : 'points'] as num? ?? 0)}',
  ].join(', ');
}

/// "(→ 1½)" when a team's projected points differ from what is settled.
String projectedNote(TeamRow row) => row.projected == row.points ? '' : ' (heading for ${pointsText(row.projected)})';

// ---- the team pot ------------------------------------------------------------------------------------------------------

/// "70% / 30%" for places paying 70 and 30 percent; "winner takes all" for [100].
String potPlacesText(List<num> places) => places.length <= 1 ? 'winner takes all' : places.map((p) => '${p.round()}%').join(' / ');

/// The percents typed as "70, 30" or "70/30": whole numbers adding to 100, highest first, 1 to 8 of them. Null otherwise.
List<int>? parsePotPlaces(String text) {
  final parts = text.replaceAll('%', '').split(RegExp(r'[,\s/]+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty || parts.length > 8) return null;
  final out = <int>[];
  for (final p in parts) {
    final v = int.tryParse(p);
    if (v == null || v < 0 || v > 100) return null;
    if (out.isNotEmpty && v > out.last) return null;
    out.add(v);
  }
  return out.fold<int>(0, (a, b) => a + b) == 100 ? out : null;
}

class PotShare {
  const PotShare({required this.teamId, required this.rank, required this.tied, required this.shareCents});

  final String teamId;
  final int rank;
  final bool tied;
  final int shareCents;
}

class PotView {
  const PotView({
    required this.entryCents,
    required this.potCents,
    required this.playerCount,
    required this.isFinal,
    required this.pending,
    required this.returned,
    required this.tie,
    required this.tiebreakTeamId,
    required this.tiebreakNote,
    required this.places,
    required this.shares,
    required this.nets,
  });

  final int entryCents;
  final int potCents;
  final int playerCount;
  final bool isFinal;
  final bool pending;
  final bool returned;
  final String tie;
  final String? tiebreakTeamId;
  final String? tiebreakNote;
  final List<num> places;
  final List<PotShare> shares;
  final Map<String, int> nets;
}

PotView? potViewOf(Map<String, dynamic>? doc) {
  if (doc == null) return null;
  int n(Object? v) => v is num ? v.round() : 0;
  final tb = doc['tiebreak'];
  return PotView(
    entryCents: n(doc['entryCents']),
    potCents: n(doc['potCents']),
    playerCount: n(doc['playerCount']),
    isFinal: doc['final'] == true,
    pending: doc['pending'] == true,
    returned: doc['returned'] == true,
    tie: doc['tie'] == 'tiebreak' ? 'tiebreak' : 'split',
    tiebreakTeamId: tb is Map ? tb['teamId'] as String? : null,
    tiebreakNote: tb is Map ? tb['note'] as String? : null,
    places: doc['places'] is List && (doc['places'] as List).isNotEmpty ? [for (final p in doc['places'] as List) p as num] : const [100],
    shares: [
      for (final t in (doc['teams'] as List?) ?? const [])
        PotShare(teamId: '${(t as Map)['teamId']}', rank: n(t['rank']), tied: t['tied'] == true, shareCents: n(t['shareCents'])),
    ],
    nets: {for (final e in ((doc['nets'] as Map?) ?? const {}).entries) '${e.key}': n(e.value)},
  );
}

String _cents(int c) => c % 100 == 0 ? '\$${c ~/ 100}' : '\$${(c / 100).toStringAsFixed(2)}';

/// The headline of the pot: "Pot $80 from 4 players ($20 each), winner takes all. If it ended now."
String potHeadline(PotView p) =>
    'Pot ${_cents(p.potCents)} from ${p.playerCount} ${p.playerCount == 1 ? 'player' : 'players'} (${_cents(p.entryCents)} each), ${potPlacesText(p.places)}. ${p.isFinal ? 'Final.' : 'If it ended now.'}';

/// One line per place that is paid: "Aces take $80", "Aces and Birdies share $80 (tied)". Teams paid nothing are left out.
List<String> potShareLines(PotView p, Map<String, String> names) {
  if (p.returned) return ['Nobody has team points, so every entry goes back.'];
  final lines = <String>[];
  final byRank = <int, List<PotShare>>{};
  for (final s in p.shares.where((s) => s.shareCents > 0)) {
    byRank.putIfAbsent(s.rank, () => []).add(s);
  }
  for (final rank in byRank.keys.toList()..sort()) {
    final group = byRank[rank]!;
    final label = group.map((s) => names[s.teamId] ?? s.teamId).join(' and ');
    if (group.length == 1) {
      lines.add('$label take ${_cents(group.first.shareCents)}');
    } else {
      lines.add('$label share ${_cents(group.fold<int>(0, (a, s) => a + s.shareCents))} (tied)');
    }
  }
  if (p.pending) lines.add('Waiting for the tiebreaker: the organizer names the winner of the tie for first.');
  return lines;
}

// ---- the cup: dormant and won --------------------------------------------------------------------------------------------

/// Every player a cup announcement names (the ones who sealed it, and the ones they beat), so their names can be looked up once.
Set<String> cupPeople(Map<String, dynamic> data) => {
  for (final s in (data['sealed'] as List?) ?? const []) ...[
    if ((s as Map)['playerId'] is String) s['playerId'] as String,
    for (final id in (s['winnerIds'] as List?) ?? const []) '$id',
    for (final id in (s['loserIds'] as List?) ?? const []) '$id',
  ],
};

String _joinNames(List<String> names) => names.length <= 1 ? names.join() : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';

/// "Jake sealed it by winning hole 10 (10&8) against Sam", for each part that settled and decided it; empty when none did.
String sealedText(Map<String, dynamic> data, String Function(String id) name) {
  final parts = <String>[];
  for (final raw in (data['sealed'] as List?) ?? const []) {
    final s = Map<String, dynamic>.from(raw as Map);
    final who = s['playerId'] is String ? name(s['playerId'] as String) : _joinNames([for (final id in (s['winnerIds'] as List?) ?? const []) name('$id')]);
    if (who.isEmpty) continue;
    final losers = _joinNames([for (final id in (s['loserIds'] as List?) ?? const []) name('$id')]);
    final hole = s['hole'] is num ? ' by winning hole ${(s['hole'] as num).toInt()}' : '';
    final margin = s['margin'] is String ? ' (${s['margin']})' : '';
    parts.add('$who sealed it$hole$margin${losers.isEmpty ? '' : ' against $losers'}');
  }
  return parts.join('; ');
}

String _standingsText(Map<String, dynamic> data) {
  final rows = [for (final r in (data['standings'] as List?) ?? const []) Map<String, dynamic>.from(r as Map)]..sort((a, b) => (b['points'] as num).compareTo(a['points'] as num));
  return rows.map((r) => '${r['name']} ${pointsText(r['points'] as num)}').join(', ');
}

/// The announcement as one sentence. [kind] is 'dormant' (the leader cannot lose, a rival can still tie) or 'decided' (won, or finished level).
String cupLine(String kind, Map<String, dynamic> data, String Function(String id) name) {
  final leader = data['leaderName'];
  final standings = _standingsText(data).isEmpty ? '' : ' ${_standingsText(data)}.';
  final sealed = sealedText(data, name);
  final tail = sealed.isEmpty ? '' : ' $sealed.';
  if (kind == 'dormant') {
    return "$leader can't lose the cup now (a rival can only tie it).$standings$tail";
  }
  if (leader == null) {
    return 'The cup finished level: ${_joinNames([for (final n in (data['tiedNames'] as List?) ?? const []) '$n'])}.$standings$tail';
  }
  return '$leader win the cup!$standings$tail';
}
