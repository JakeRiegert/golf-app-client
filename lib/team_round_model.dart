import 'match_card_model.dart';
import 'match_model.dart';

// One round's team points as the detail screen shows them: the totals, and either a line per match or a card per team.
// No Firebase and no widgets (unit-tested). The server decides (functions/src/teamRules.ts, teamPoints.ts); this joins the
// round's team document with the match document so a line can name its players and say how the match stands.

num _n(Object? v) => v is num ? v : 0;

class TeamTotals {
  const TeamTotals({required this.points, required this.projected, required this.remaining});
  final num points;
  final num projected;
  final num remaining;
}

enum MatchStage { done, live, toPlay }

class TeamMatchRow {
  const TeamMatchRow({
    required this.matchId,
    required this.groupId,
    required this.teamIds,
    required this.problem,
    required this.points,
    required this.projected,
    required this.unsettled,
    required this.summary,
  });

  final String matchId;
  final String groupId;
  // The team of side 0 and of side 1; null when the match cannot count.
  final List<String>? teamIds;
  final String? problem;
  final List<num> points;
  final List<num> projected;
  final num unsettled;
  // The match itself (players, status, holes); null until its document exists.
  final MatchSummary? summary;

  bool involves(String id) => summary?.involves(id) ?? false;

  MatchStage get stage {
    if (unsettled <= 0) return MatchStage.done;
    final played = summary?.holes.any((h) => h.complete) ?? false;
    return played ? MatchStage.live : MatchStage.toPlay;
  }

  // The side ahead: by points once settled, else by who leads the part being played. Null when level.
  int? get leaderSide {
    if (stage == MatchStage.done) {
      if (points[0] == points[1]) return null;
      return points[0] > points[1] ? 0 : 1;
    }
    return summary?.leader;
  }
}

class AggTeam {
  const AggTeam({required this.teamId, required this.total, required this.counted, required this.missing, required this.rank, required this.points});
  final String teamId;
  final num? total;
  final List<({String playerId, num toPar})> counted;
  final int missing;
  // 1 for the best; teams level on the total share a rank.
  final int rank;
  // What the round gives this team: settled points once it has ended, otherwise what the place pays now.
  final num points;
}

class AggregateView {
  const AggregateView({
    required this.teams,
    required this.fill,
    required this.count,
    required this.stableford,
    required this.net,
    required this.places,
    required this.missingFormat,
    required this.noHandicap,
  });
  final List<AggTeam> teams;
  final num fill;
  final int count;
  final bool stableford;
  final bool net;
  final List<num> places;
  final bool missingFormat;
  final int noHandicap;

  Set<String> get playerIds => {for (final t in teams) for (final c in t.counted) c.playerId};
}

class TeamRoundView {
  const TeamRoundView({required this.ended, required this.source, required this.totals, required this.matches, required this.aggregate, required this.playersInMatches});

  final bool ended;
  // 'match', 'aggregate' or 'none'.
  final String source;
  final Map<String, TeamTotals> totals;
  final List<TeamMatchRow> matches;
  final AggregateView? aggregate;
  final Map<String, int> playersInMatches;

  TeamTotals totalsOf(String teamId) => totals[teamId] ?? const TeamTotals(points: 0, projected: 0, remaining: 0);

  /// Something to say about what is still to come: a projection differs from what is settled.
  bool get moving => !ended && totals.values.any((t) => t.projected != t.points);

  /// The matches with the viewer's own first; the rest keep the server's order.
  List<TeamMatchRow> matchesMineFirst(String uid) {
    final indexed = [for (var i = 0; i < matches.length; i++) (i: i, m: matches[i])];
    indexed.sort((a, b) {
      final byMine = (b.m.involves(uid) ? 1 : 0).compareTo(a.m.involves(uid) ? 1 : 0);
      return byMine != 0 ? byMine : a.i.compareTo(b.i);
    });
    return [for (final e in indexed) e.m];
  }

  /// Every player a line names, so their names can be looked up once.
  Set<String> get playerIds => {
        for (final m in matches) ...?m.summary?.sides.expand((s) => s),
        ...?aggregate?.playerIds,
      };

  static TeamRoundView from(Map<String, dynamic> teamsDoc, Map<String, dynamic>? matchDoc, MatchSetup setup) {
    final ended = teamsDoc['ended'] == true;
    final source = teamsDoc['source'] is String ? teamsDoc['source'] as String : 'none';
    final rawTotals = teamsDoc['totals'] is Map ? Map<String, dynamic>.from(teamsDoc['totals'] as Map) : const <String, dynamic>{};
    final totals = {
      for (final e in rawTotals.entries)
        if (e.value is Map) e.key: TeamTotals(points: _n((e.value as Map)['points']), projected: _n((e.value as Map)['projected']), remaining: _n((e.value as Map)['remaining'])),
    };

    final byId = <String, Map<String, dynamic>>{
      for (final m in (matchDoc?['matches'] as List?) ?? const [])
        if (m is Map && m['matchId'] is String) m['matchId'] as String: Map<String, dynamic>.from(m),
    };
    final matches = [
      for (final raw in (teamsDoc['matches'] as List?) ?? const [])
        if (raw is Map) _matchRow(Map<String, dynamic>.from(raw), byId, setup),
    ];

    AggregateView? aggregate;
    final agg = teamsDoc['aggregate'];
    if (source == 'aggregate' && agg is Map) aggregate = _aggregate(Map<String, dynamic>.from(agg), totals, ended);

    final inMatches = teamsDoc['playersInMatches'] is Map
        ? {for (final e in (teamsDoc['playersInMatches'] as Map).entries) '${e.key}': _n(e.value).toInt()}
        : const <String, int>{};
    return TeamRoundView(ended: ended, source: source, totals: totals, matches: matches, aggregate: aggregate, playersInMatches: inMatches);
  }
}

TeamMatchRow _matchRow(Map<String, dynamic> line, Map<String, Map<String, dynamic>> byId, MatchSetup setup) {
  List<num> pair(Object? v) => v is List && v.length == 2 ? [_n(v[0]), _n(v[1])] : <num>[0, 0];
  final matchId = '${line['matchId']}';
  final doc = byId[matchId];
  final teams = line['teams'];
  return TeamMatchRow(
    matchId: matchId,
    groupId: '${line['groupId']}',
    teamIds: teams is List && teams.length == 2 ? ['${teams[0]}', '${teams[1]}'] : null,
    problem: line['problem'] as String?,
    points: pair(line['points']),
    projected: pair(line['projected']),
    unsettled: _n(line['unsettled']),
    summary: doc == null ? null : MatchSummary.from(doc, setup),
  );
}

AggregateView _aggregate(Map<String, dynamic> agg, Map<String, TeamTotals> totals, bool ended) {
  final stableford = agg['format'] == 'stableford';
  final higher = agg['higherIsBetter'] == true || stableford;
  final raw = [for (final t in (agg['teams'] as List?) ?? const []) if (t is Map) Map<String, dynamic>.from(t)];
  raw.sort((a, b) {
    final x = a['total'], y = b['total'];
    if (x is! num && y is! num) return 0;
    if (x is! num) return 1;
    if (y is! num) return -1;
    return higher ? y.compareTo(x) : x.compareTo(y);
  });
  final teams = <AggTeam>[];
  for (var i = 0; i < raw.length; i++) {
    final t = raw[i];
    final total = t['total'] is num ? t['total'] as num : null;
    final previous = i > 0 ? teams[i - 1] : null;
    final rank = previous != null && previous.total == total ? previous.rank : i + 1;
    final id = '${t['teamId']}';
    final tot = totals[id];
    teams.add(AggTeam(
      teamId: id,
      total: total,
      counted: [for (final c in (t['counted'] as List?) ?? const []) if (c is Map) (playerId: '${c['playerId']}', toPar: _n(c['toPar']))],
      missing: _n(t['missing']).toInt(),
      rank: rank,
      points: tot == null ? 0 : (ended ? tot.points : tot.projected),
    ));
  }
  final places = agg['places'];
  return AggregateView(
    teams: teams,
    fill: _n(agg['fill']),
    count: agg['count'] is num ? (agg['count'] as num).toInt() : 4,
    stableford: stableford,
    net: agg['scoring'] != 'gross',
    places: places is List && places.isNotEmpty ? [for (final p in places) _n(p)] : const [1],
    missingFormat: agg['missingFormat'] == true,
    noHandicap: agg['noHandicap'] is List ? (agg['noHandicap'] as List).length : 0,
  );
}

const _ordinals = ['1st', '2nd', '3rd', '4th', '5th', '6th', '7th', '8th'];

String ordinalOf(int place) => place >= 1 && place <= _ordinals.length ? _ordinals[place - 1] : '${place}th';

/// "Best 4 net \u00B7 1st 3, 2nd 1".
String aggregateHeadline(AggregateView a) {
  final scoring = a.stableford ? 'Stableford' : (a.net ? 'net' : 'gross');
  final pays = [for (var i = 0; i < a.places.length; i++) '${ordinalOf(i + 1)} ${pointsText(a.places[i])}'].join(', ');
  return 'Best ${a.count} $scoring \u00B7 $pays';
}

/// A score as the aggregate shows it: to par for stroke play (E, +2, \u22123), a plain number for Stableford.
String aggregateScoreText(num? value, {required bool stableford}) {
  if (value == null) return '\u2013';
  final v = value.round();
  if (stableford) return '$v';
  if (v == 0) return 'E';
  return v > 0 ? '+$v' : '\u2212${-v}';
}

/// The projected score of a two team round: "2\u00BD \u2013 1\u00BD"; null when nothing is moving.
String? projectedText(TeamRoundView view, List<String> teamIds) {
  if (!view.moving || teamIds.length != 2) return null;
  return '${pointsText(view.totalsOf(teamIds[0]).projected)} \u2013 ${pointsText(view.totalsOf(teamIds[1]).projected)}';
}
