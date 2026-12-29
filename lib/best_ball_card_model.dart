import 'best_ball_model.dart';
import 'round_mode/rm_model.dart' show allocateStrokes;
import 'scoring_helpers.dart' show holesOfRound;
import 'stableford_card_model.dart' show roundTeeName, roundYards;

// What the best ball side screens draw, worked out on the phone from a side's cards: each player's ball on every hole,
// which ball(s) counted, the side's score to par, and the running total. No Firebase and no widgets (unit-tested).
// The server decides every rank (functions/src/bestBallRules.ts); the numbers here are the same sums, so a side's
// total matches its row on the board.

/// One player's current score on a hole (from the cards).
class CardBall {
  const CardBall(this.strokes, {this.pickup = false});
  final int strokes;
  final bool pickup;
}

/// A card document ({ holes: { "3": { strokes, kind } } }) as hole -> ball.
Map<int, CardBall> cardBalls(Map? card) {
  final out = <int, CardBall>{};
  final holes = card?['holes'];
  if (holes is! Map) return out;
  holes.forEach((key, value) {
    final hole = int.tryParse('$key');
    if (hole == null || value is! Map || value['strokes'] is! num) return;
    out[hole] = CardBall((value['strokes'] as num).toInt(), pickup: value['kind'] == 'pickup');
  });
  return out;
}

/// Each player's playing handicap at the format's allowance, from the best ball document, or null for a document older
/// than the field being stored (net cannot be drawn then).
Map<String, int>? bestBallPlaying(Map? standings) {
  final raw = standings?['playing'];
  if (raw is! Map) return null;
  return {for (final e in raw.entries) '${e.key}': (e.value as num).toInt()};
}

class SideBall {
  const SideBall({required this.playerId, required this.strokes, required this.net, required this.received, required this.pickup, required this.counted});

  final String playerId;
  final int strokes;
  final int net;
  final int received;
  final bool pickup;
  // Solid on the hole table. Two balls tied for the last counting place are both counted.
  final bool counted;

  int value(bool netView) => netView ? net : strokes;
}

class SideHole {
  const SideHole({required this.hole, required this.par, required this.yards, required this.balls, required this.complete, required this.toPar, required this.running});

  final int hole;
  final int par;
  final int? yards;
  // One per member, in the side's order; null for a member with no score on the hole yet.
  final List<SideBall?> balls;
  // Every member has a score, so the hole counts toward the side.
  final bool complete;
  final int? toPar;
  // The side's total to par through this hole, null until the hole is complete.
  final int? running;

  bool get anyScore => balls.any((b) => b != null);
}

class SideSheet {
  const SideSheet({required this.members, required this.holes, required this.net, required this.count});

  final List<String> members;
  final List<SideHole> holes;
  final bool net;
  final int count;

  int get thru => holes.where((h) => h.complete).length;
  int get toPar => holes.fold(0, (a, h) => a + (h.toPar ?? 0));

  Iterable<SideHole> _nine(bool front) => front ? holes.take(9) : holes.skip(9);
  int outToPar() => _nine(true).fold(0, (a, h) => a + (h.toPar ?? 0));
  int inToPar() => _nine(false).fold(0, (a, h) => a + (h.toPar ?? 0));

  /// A member's strokes (in this view) over a nine, counting the holes they have a score on.
  int memberSum(int memberIndex, {required bool front}) => _nine(front).fold(0, (a, h) => a + (h.balls[memberIndex]?.value(net) ?? 0));

  /// How many holes each member's ball counted on.
  int countedBy(int memberIndex) => holes.where((h) => h.complete && (h.balls[memberIndex]?.counted ?? false)).length;
}

SideSheet buildSideSheet({
  required List<String> members,
  required List<int> holes,
  required int Function(int hole) parOf,
  required int? Function(int hole) strokeIndexOf,
  required int? Function(int hole) yardsOf,
  required Map<String, int> playing,
  required Map<String, Map<int, CardBall>> cards,
  required int count,
  required bool net,
}) {
  final indexes = [for (final h in holes) strokeIndexOf(h) ?? h];
  final received = {for (final id in members) id: allocateStrokes(playing[id] ?? 0, indexes)};
  final out = <SideHole>[];
  var running = 0;
  for (var at = 0; at < holes.length; at++) {
    final hole = holes[at];
    final par = parOf(hole);
    final present = <int>[];
    final raw = <SideBall?>[];
    for (var m = 0; m < members.length; m++) {
      final b = cards[members[m]]?[hole];
      if (b == null) {
        raw.add(null);
        continue;
      }
      final r = received[members[m]]![at];
      raw.add(SideBall(playerId: members[m], strokes: b.strokes, net: b.strokes - r, received: r, pickup: b.pickup, counted: false));
      present.add(m);
    }
    final complete = present.length == members.length && members.isNotEmpty;
    if (present.isEmpty) {
      out.add(SideHole(hole: hole, par: par, yards: yardsOf(hole), balls: raw, complete: false, toPar: null, running: null));
      continue;
    }
    // Best first: lowest to par, a real score before a pickup at equal strokes; the member order breaks the rest.
    int toParOf(int m) => raw[m]!.value(net) - par;
    present.sort((a, b) {
      final d = toParOf(a) - toParOf(b);
      if (d != 0) return d;
      final p = (raw[a]!.pickup ? 1 : 0) - (raw[b]!.pickup ? 1 : 0);
      return p != 0 ? p : a.compareTo(b);
    });
    final take = count < present.length ? count : present.length;
    final last = present[take - 1];
    final marked = <int>{
      for (var i = 0; i < present.length; i++)
        if (i < take || (toParOf(present[i]) == toParOf(last) && raw[present[i]]!.pickup == raw[last]!.pickup)) present[i],
    };
    final balls = [
      for (var m = 0; m < members.length; m++)
        raw[m] == null
            ? null
            : SideBall(playerId: raw[m]!.playerId, strokes: raw[m]!.strokes, net: raw[m]!.net, received: raw[m]!.received, pickup: raw[m]!.pickup, counted: complete && marked.contains(m)),
    ];
    int? toPar;
    int? total;
    if (complete) {
      toPar = present.take(take).fold<int>(0, (a, m) => a + toParOf(m));
      running += toPar;
      total = running;
    }
    out.add(SideHole(hole: hole, par: par, yards: yardsOf(hole), balls: balls, complete: complete, toPar: toPar, running: total));
  }
  return SideSheet(members: members, holes: out, net: net, count: count);
}

/// "Kim & Pat" for a side.
String sideTitle(List<String> ids, String Function(String id) name) => ids.map(name).join(' & ');

/// The rows of the board for a group filter: null = every side, else only that group's sides. Ranks stay field-wide.
List<BestBallEntry> filterByGroup(List<BestBallEntry> ordered, String? groupId) => groupId == null ? ordered : [for (final e in ordered) if (e.groupId == groupId) e];

/// The side (row) a player is on, or null.
BestBallEntry? sideOf(List<BestBallEntry> entries, String playerId) {
  for (final e in entries) {
    if (e.playerIds.contains(playerId)) return e;
  }
  return null;
}

/// How a side stands against the rest in this view: "Leading by 2", "2 behind Kim & Pat", "Tied for the lead", or ''.
String standingLine(BestBallEntry me, List<BestBallEntry> ordered, bool net, String Function(BestBallEntry e) title) {
  final mine = me.view(net);
  if (mine == null) return '';
  BestBallEntry? bestOther;
  for (final e in ordered) {
    if (identical(e, me) || e.sideId == me.sideId) continue;
    if (e.view(net) != null) {
      bestOther = e;
      break;
    }
  }
  if (bestOther == null) return '';
  final theirs = bestOther.view(net)!;
  final diff = mine.toPar - theirs.toPar;
  if (diff < 0) return 'Leading by ${-diff}';
  if (diff == 0) return mine.rank == 1 ? 'Tied for the lead' : 'Level with ${title(bestOther)}';
  return '$diff behind ${title(bestOther)}';
}

/// The round's holes as the screens need them: the holes in play, and par, stroke index and yardage by hole number.
class RoundCourse {
  RoundCourse(Map<String, dynamic> round)
    : holes = holesOfRound((round['firstHole'] as num?)?.toInt() ?? 1, (round['holesPlanned'] as num?)?.toInt() ?? 18, [for (final h in (round['skippedHoles'] as List?) ?? const []) (h as num).toInt()]),
      _course = [for (final h in ((round['course'] as Map?)?['holes'] as List?) ?? const []) h as Map],
      _yards = roundYards(round),
      tee = roundTeeName(round);

  final List<int> holes;
  final List<Map> _course;
  final List<int?> _yards;
  final String? tee;

  int parOf(int hole) => hole >= 1 && hole <= _course.length ? ((_course[hole - 1]['par'] as num?)?.toInt() ?? 4) : 4;
  int? strokeIndexOf(int hole) => hole >= 1 && hole <= _course.length ? (_course[hole - 1]['strokeIndex'] as num?)?.toInt() : null;
  int? yardsOf(int hole) => hole >= 1 && hole <= _yards.length ? _yards[hole - 1] : null;
  bool get hasYards => holes.any((h) => yardsOf(h) != null);
}
