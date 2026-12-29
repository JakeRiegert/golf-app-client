import 'match_model.dart' show pointsText;
import 'team_round_model.dart' show TeamTotals;

// The cup as the Games tab and its detail screen show it: every round's team points added up. No Firebase and no widgets
// (unit-tested). The server decides (functions/src/teamRules.ts cupState, teamPoints.ts); this reads its tournament team
// document and finds the words.

num _n(Object? v) => v is num ? v : 0;

enum CupState { open, dormant, won, tied }

class CupTeam {
  const CupTeam({required this.teamId, required this.name, required this.color, required this.points, required this.projected, required this.remaining});
  final String teamId;
  final String name;
  final String? color;
  final num points;
  final num projected;
  final num remaining;
}

enum DayStage { done, live, toPlay }

class CupDay {
  const CupDay({required this.roundId, required this.number, required this.name, required this.stage, required this.source, required this.pool, required this.totals});
  final String roundId;
  final int number;
  final String? name;
  final DayStage stage;
  // 'match' or 'aggregate'.
  final String source;
  // Every point the day can hand out, settled and to play; null while its figures are not there yet.
  final num? pool;
  final Map<String, TeamTotals> totals;

  /// The same day with the points read from the round's own team document (a cup document written before it carried them).
  CupDay withTotals(Map<String, TeamTotals> t) => CupDay(roundId: roundId, number: number, name: name, stage: stage, source: source, pool: pool, totals: t);

  TeamTotals totalsOf(String teamId) => totals[teamId] ?? const TeamTotals(points: 0, projected: 0, remaining: 0);
  String get label => 'Day $number';
  String get title => name == null || name!.isEmpty ? label : '$label \u00B7 $name';
}

class CupView {
  const CupView({required this.enabled, required this.teams, required this.days, required this.pool, required this.state, required this.leaderTeamId, required this.banner});

  final bool enabled;
  // In the server's order: the most points first.
  final List<CupTeam> teams;
  final List<CupDay> days;
  final num? pool;
  final CupState state;
  final String? leaderTeamId;
  // The latest announcement (dormant, won or level) while it still stands.
  final Map<String, dynamic>? banner;

  static const off = CupView(enabled: false, teams: [], days: [], pool: null, state: CupState.open, leaderTeamId: null, banner: null);

  bool get twoTeams => teams.length == 2;
  int get daysDone => days.where((d) => d.stage == DayStage.done).length;
  bool get live => days.any((d) => d.stage == DayStage.live);

  /// What it takes to win a two team cup: more than half of every point there is. Null with another number of teams, or before the pool is known.
  num? get clinch => twoTeams && pool != null && pool! > 0 ? pool! / 2 + 0.5 : null;

  CupTeam? teamById(String? id) => id == null ? null : teams.where((t) => t.teamId == id).firstOrNull;

  /// The small word on the card: AFTER 2 OF 3, LIVE, FINAL, NOT STARTED.
  String get status {
    if (days.isEmpty) return 'NOT STARTED';
    if (live) return 'LIVE';
    if (daysDone == days.length) return 'FINAL';
    return daysDone == 0 ? 'NOT STARTED' : 'AFTER $daysDone OF ${days.length}';
  }

  /// The one line under the bar: what the leader needs, or how the cup ended.
  /// The team in front, or null while level.
  String? get frontTeamId {
    if (leaderTeamId != null) return leaderTeamId;
    if (teams.isEmpty) return null;
    final top = teams.map((t) => t.points).reduce((a, b) => a > b ? a : b);
    final leaders = teams.where((t) => t.points == top).toList();
    return leaders.length == 1 ? leaders.single.teamId : null;
  }

  String? get headline {
    if (teams.isEmpty) return null;
    final leader = teamById(leaderTeamId);
    switch (state) {
      case CupState.won:
        return leader == null ? null : '${leader.name} wins';
      case CupState.tied:
        return 'All square';
      case CupState.dormant:
        return 'Dormy';
      case CupState.open:
        break;
    }
    final top = teams.map((t) => t.points).reduce((a, b) => a > b ? a : b);
    final leaders = teams.where((t) => t.points == top).toList();
    return leaders.length == 1 ? '${leaders.single.name} leads' : 'All square';
  }

  /// "12 points in the cup \u00B7 6\u00BD clinches"; null until the pool is known.
  String? get poolLine {
    if (pool == null || pool! <= 0) return null;
    final base = '${pointsText(pool!)} points in the cup';
    return clinch == null ? base : '$base \u00B7 ${pointsText(clinch!)} clinches';
  }

  static CupView from(Map<String, dynamic>? doc) {
    if (doc == null || doc['enabled'] != true) return CupView.off;
    final teams = [
      for (final t in (doc['teams'] as List?) ?? const [])
        if (t is Map)
          CupTeam(
            teamId: '${t['teamId']}',
            name: '${t['name'] ?? t['teamId']}',
            color: t['color'] as String?,
            points: _n(t['points']),
            projected: _n(t['projected']),
            remaining: _n(t['remaining']),
          ),
    ];
    final days = <CupDay>[];
    final rounds = (doc['rounds'] as List?) ?? const [];
    for (var i = 0; i < rounds.length; i++) {
      final r = rounds[i];
      if (r is! Map) continue;
      final status = '${r['status']}';
      final rawTotals = r['totals'] is Map ? Map<String, dynamic>.from(r['totals'] as Map) : const <String, dynamic>{};
      days.add(CupDay(
        roundId: '${r['roundId']}',
        number: r['number'] is num ? (r['number'] as num).toInt() : i + 1,
        name: r['name'] as String?,
        // A round that has ended (waiting for the organizer's final say or finalized) is played; only a round in progress is live.
        stage: status == 'finalized' || status == 'pending_review' ? DayStage.done : (status == 'scheduled' ? DayStage.toPlay : DayStage.live),
        source: '${r['source']}',
        pool: r['pool'] is num ? r['pool'] as num : null,
        totals: teamTotalsFrom(rawTotals),
      ));
    }
    final cup = doc['cup'] is Map ? Map<String, dynamic>.from(doc['cup'] as Map) : const <String, dynamic>{};
    final state = switch (cup['state']) {
      'dormant' => CupState.dormant,
      'won' => CupState.won,
      'tied' => CupState.tied,
      _ => CupState.open,
    };
    return CupView(
      enabled: true,
      teams: teams,
      days: days,
      pool: doc['pool'] is num ? doc['pool'] as num : null,
      state: state,
      leaderTeamId: cup['leaderTeamId'] as String?,
      banner: cup['banner'] is Map ? Map<String, dynamic>.from(cup['banner'] as Map) : null,
    );
  }
}

/// The points of each team from a `totals` map ({teamId: {points, projected, remaining}}); empty when there is none.
Map<String, TeamTotals> teamTotalsFrom(Object? raw) => {
  if (raw is Map)
    for (final e in raw.entries)
      if (e.value is Map) '${e.key}': TeamTotals(points: _n((e.value as Map)['points']), projected: _n((e.value as Map)['projected']), remaining: _n((e.value as Map)['remaining'])),
};

/// "5\u00BD \u2013 2\u00BD" for a two team day or cup.
String pairText(num a, num b) => '${pointsText(a)} \u2013 ${pointsText(b)}';

/// What a day is made of, in two words.
String daySource(CupDay d) => d.source == 'match' ? 'Matches' : 'By score';

String dollarsText(int cents) => cents % 100 == 0 ? '\$${cents ~/ 100}' : '\$${(cents / 100).toStringAsFixed(2)}';

/// The word on the team pot: FINAL once every round is finalized; TIEBREAK while a level finish waits for the organizer's
/// pick; CLINCHED when the cup is won and the pot is winner takes all (a lower place can still move, so a split pot never
/// clinches); otherwise LIVE.
String potStatus({required bool isFinal, required bool pending, required bool cupWon, required int places}) {
  if (isFinal) return 'FINAL';
  if (pending) return 'TIEBREAK';
  if (cupWon && places <= 1) return 'CLINCHED';
  return 'LIVE';
}
