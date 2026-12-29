import 'round_mode/rm_model.dart' show allocateStrokes;
import 'scoring_helpers.dart' show ScoreRow;
import 'stableford_model.dart';

// What the Stableford card and its detail screen draw, worked out from what the phone already has: each player's points
// on every hole, the golf word for it, the OUT / IN / handicap / total lines, and the guide of every score and its points.
// No Firebase and no widgets (unit-tested). The server decides the totals and the places (stablefordRules.ts); the points
// on a hole are the same sum it does, so the holes add up to the server's points.

enum PointsTone { great, par, normal, dim }

/// "BIRDIE", "PAR"... the word for a score [diff] over par, or PICKUP.
String holeWord(int diff, {required bool pickup, int? gross}) {
  if (pickup) return 'PICKUP';
  if (gross == 1) return 'ACE';
  if (diff <= -3) return 'ALBATROSS';
  if (diff == -2) return 'EAGLE';
  if (diff == -1) return 'BIRDIE';
  if (diff == 0) return 'PAR';
  if (diff == 1) return 'BOGEY';
  if (diff == 2) return 'DOUBLE BOGEY';
  return 'TRIPLE OR WORSE';
}

/// Points for a hole scored [diff] over par under this table (the same as holePoints in the server's rules).
int stablefordPointsFor(StablefordSetup s, int diff) {
  if (diff >= 2) return s.worse;
  if (diff == 1) return s.bogey;
  if (diff == 0) return s.par;
  if (diff == -1) return s.birdie;
  if (diff == -2) return s.eagle;
  return s.albatross;
}

/// How to colour a hole's points: birdie or better gold, par green, the worst score dim.
PointsTone pointsTone(StablefordSetup s, int points) {
  if (points >= s.birdie && s.birdie > s.par) return PointsTone.great;
  if (points == s.par) return PointsTone.par;
  if (points <= s.worse) return PointsTone.dim;
  return PointsTone.normal;
}

class StablefordHole {
  const StablefordHole({required this.hole, required this.par, required this.yards, required this.gross, required this.pickup, required this.strokes, required this.points, required this.word});

  final int hole;
  final int par;
  final int? yards;
  // Null while the hole has no score.
  final int? gross;
  final bool pickup;
  // Handicap strokes received on the hole (net tables only).
  final int strokes;
  final int? points;
  final String word;

  bool get scored => points != null;
}

class StablefordSheet {
  const StablefordSheet({required this.entry, required this.holes});

  final StablefordEntry entry;
  final List<StablefordHole> holes;

  String get playerId => entry.playerId;

  int _sum(Iterable<StablefordHole> hs) => hs.fold(0, (a, h) => a + (h.points ?? 0));

  /// The points over the first nine holes in play (all of them when there are nine or fewer).
  int get out => _sum(holes.take(9));
  int get inn => holes.length > 9 ? _sum(holes.skip(9)) : 0;

  /// The points the holes add up to. The server's own figure is [entry].points; they match unless a score is mid-flight.
  int get holePointsTotal => _sum(holes);
}

/// Everyone's holes, in the server's order (best first). [net] is whether the table counts handicap strokes.
List<StablefordSheet> buildStablefordSheets({
  required StablefordSetup setup,
  required List<int> holes,
  required int Function(int hole) parOf,
  required int? Function(int hole) strokeIndexOf,
  required int? Function(int hole) yardsOf,
  required Map<String, int> playingHandicaps,
  required Map<String, Map<int, ScoreRow>> latest,
  required List<StablefordEntry> entries,
}) {
  final indexes = [for (final h in holes) strokeIndexOf(h) ?? h];
  final out = <StablefordSheet>[];
  for (final e in entries) {
    final received = setup.net && playingHandicaps[e.playerId] != null ? allocateStrokes(playingHandicaps[e.playerId]!, indexes) : List<int>.filled(holes.length, 0);
    // The high-handicap rule goes by the handicap the round added (the server uses the rounded index).
    final high = setup.highMin != null && setup.addHandicap && e.handicap >= setup.highMin!;
    final rows = latest[e.playerId] ?? const <int, ScoreRow>{};
    final hs = <StablefordHole>[];
    for (var at = 0; at < holes.length; at++) {
      final hole = holes[at];
      final par = parOf(hole);
      final row = rows[hole];
      if (row == null) {
        hs.add(StablefordHole(hole: hole, par: par, yards: yardsOf(hole), gross: null, pickup: false, strokes: received[at], points: null, word: ''));
        continue;
      }
      final used = setup.net ? row.strokes - received[at] : row.strokes;
      final diff = used - par;
      int points;
      if (row.isPickup) {
        points = setup.worse;
      } else if (diff == 2 && high && setup.highPoints != null) {
        points = setup.highPoints!;
      } else {
        points = stablefordPointsFor(setup, diff);
      }
      hs.add(StablefordHole(hole: hole, par: par, yards: yardsOf(hole), gross: row.strokes, pickup: row.isPickup, strokes: received[at], points: points, word: holeWord(diff, pickup: row.isPickup, gross: row.strokes)));
    }
    out.add(StablefordSheet(entry: e, holes: hs));
  }
  return out;
}

class GuideLine {
  const GuideLine(this.label, this.points, this.tone);
  final String label;
  final int points;
  final PointsTone tone;
}

/// Every score and its points under this round's table, best first, for the legend.
List<GuideLine> stablefordGuide(StablefordSetup s) => [
  GuideLine('Double eagle (3 under par)', s.albatross, pointsTone(s, s.albatross)),
  GuideLine('Eagle (2 under)', s.eagle, pointsTone(s, s.eagle)),
  GuideLine('Birdie (1 under)', s.birdie, pointsTone(s, s.birdie)),
  GuideLine('Par', s.par, pointsTone(s, s.par)),
  GuideLine('Bogey (1 over)', s.bogey, pointsTone(s, s.bogey)),
  GuideLine('Double bogey or worse', s.worse, PointsTone.dim),
  GuideLine('Pickup (counts as double bogey or worse)', s.worse, PointsTone.dim),
];

/// The small print under the guide: only the rule that changes a hole's points. The handicap math is the server's.
List<String> stablefordGuideNotes(StablefordSetup s) => [
  if (s.highMin != null) 'Handicap ${s.highMin} and up: a holed-out double bogey is worth ${s.highPoints}.',
];

/// The Total tab can show gross (the points from the holes) or net (the server's total with the handicap in it) when the
/// round adds the handicap. Otherwise there is only one number.
bool stablefordHasNet(StablefordSetup s) => s.addHandicap;

/// The entries in the order of the number shown: the server's order for net (or the only number), by points for gross.
List<StablefordEntry> stablefordOrdered(List<StablefordEntry> entries, {required bool gross}) {
  if (!gross) return entries;
  final out = [...entries];
  // Stable: the server's order breaks ties between equal points.
  final index = {for (var i = 0; i < out.length; i++) out[i].playerId: i};
  out.sort((a, b) {
    final ar = a.thru > 0 && !a.incomplete, br = b.thru > 0 && !b.incomplete;
    if (ar != br) return ar ? -1 : 1;
    return b.points != a.points ? b.points - a.points : index[a.playerId]!.compareTo(index[b.playerId]!);
  });
  return out;
}

/// The number the Total tab shows for a player: the server's total when [net] (the points when it has none), else the points.
String stablefordValue(StablefordEntry e, {required bool net}) => net ? (e.total == null ? '-' : '${e.total}') : '${e.points}';

/// "1", "T2", "-" or "Inc" for each player when placed by points alone.
Map<String, String> stablefordGrossPositions(List<StablefordEntry> entries) {
  final ranked = [for (final e in entries) if (e.thru > 0 && !e.incomplete) e]..sort((a, b) => b.points - a.points);
  final out = <String, String>{for (final e in entries) e.playerId: e.incomplete ? 'Inc' : '-'};
  for (var i = 0; i < ranked.length; i++) {
    final start = ranked.indexWhere((x) => x.points == ranked[i].points);
    final tied = ranked.where((x) => x.points == ranked[i].points).length > 1;
    out[ranked[i].playerId] = '${tied ? 'T' : ''}${start + 1}';
  }
  return out;
}

/// The yardage per hole for the round's default tee (or the first tee), by hole number; empty when none is entered.
List<int?> roundYards(Map<String, dynamic> round) {
  final course = round['course'];
  if (course is! Map) return const [];
  final tees = course['tees'];
  if (tees is List && tees.isNotEmpty) {
    final id = round['defaultTeeId'];
    final tee = tees.whereType<Map>().where((t) => t['id'] == id).firstOrNull ?? tees.first as Map;
    final yards = tee['yards'];
    if (yards is List) return [for (final y in yards) y is num ? y.toInt() : null];
  }
  final holes = course['holes'];
  if (holes is List) return [for (final h in holes) h is Map && h['yards'] is num ? (h['yards'] as num).toInt() : null];
  return const [];
}

/// The name of the tee the yardage is for ("Blue"), or null.
String? roundTeeName(Map<String, dynamic> round) {
  final course = round['course'];
  final tees = course is Map ? course['tees'] : null;
  if (tees is! List || tees.isEmpty) return null;
  final id = round['defaultTeeId'];
  final tee = tees.whereType<Map>().where((t) => t['id'] == id).firstOrNull ?? tees.first as Map;
  final name = tee['name'];
  return name is String && name.isNotEmpty ? name : null;
}

/// One bar on the folded card.
class StablefordBar {
  const StablefordBar({required this.playerId, required this.value, required this.fraction, required this.isMe, required this.rank, required this.tied});
  final String playerId;
  final int value;
  final double fraction;
  final bool isMe;
  final int? rank;
  final bool tied;
}

class StablefordSummary {
  const StablefordSummary({required this.bars, required this.more, required this.me, required this.leader, required this.behind, required this.thru, required this.ended, required this.addsHandicap});

  final List<StablefordBar> bars;
  // Players beyond the bars.
  final int more;
  final StablefordEntry? me;
  final StablefordEntry? leader;
  // Points between me and the leader (0 when I lead or am not playing).
  final int behind;
  // The most holes any player has finished.
  final int thru;
  final bool ended;
  final bool addsHandicap;

  bool get isEmpty => bars.isEmpty;

  /// Players with a position, best first; the top [shown], and me when I am further down.
  factory StablefordSummary.from(Map? standings, String uid, StablefordSetup setup, {int shown = 4}) {
    final all = stablefordEntries(standings);
    final ranked = [for (final e in all) if (e.total != null || e.points > 0) e];
    int valueOf(StablefordEntry e) => e.total ?? e.points;
    final top = ranked.isEmpty ? 0 : ranked.map(valueOf).reduce((a, b) => a > b ? a : b);
    StablefordEntry? me;
    for (final e in all) {
      if (e.playerId == uid) me = e;
    }
    final pick = <StablefordEntry>[...ranked.take(shown)];
    if (me != null && ranked.contains(me) && !pick.contains(me)) pick.add(me);
    final bars = [
      for (final e in pick)
        StablefordBar(playerId: e.playerId, value: valueOf(e), fraction: top <= 0 ? 0 : (valueOf(e) / top).clamp(0.0, 1.0), isMe: e.playerId == uid, rank: e.rank, tied: e.tied),
    ];
    final leader = ranked.isEmpty ? null : ranked.first;
    final behind = me != null && leader != null && ranked.contains(me) ? valueOf(leader) - valueOf(me) : 0;
    return StablefordSummary(
      bars: bars,
      more: ranked.length - pick.length,
      me: me,
      leader: leader,
      behind: behind < 0 ? 0 : behind,
      thru: all.isEmpty ? 0 : all.map((e) => e.thru).reduce((a, b) => a > b ? a : b),
      ended: standings?['ended'] == true,
      addsHandicap: setup.addHandicap,
    );
  }
}

/// "1st", "2nd", "T3"...
String ordinalPos(int? rank, bool tied) {
  if (rank == null) return '-';
  if (tied) return 'T$rank';
  final mod100 = rank % 100;
  final suffix = (mod100 >= 11 && mod100 <= 13) ? 'th' : switch (rank % 10) { 1 => 'st', 2 => 'nd', 3 => 'rd', _ => 'th' };
  return '$rank$suffix';
}
