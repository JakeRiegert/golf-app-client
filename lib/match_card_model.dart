import 'match_model.dart';

// One match as a three-score row and a strip of holes: points on each side, the status in the middle (2 UP thru 9, A/S,
// 3&2, Dormie), and who won each hole. No Firebase and no widgets (unit-tested); the server's match document decides.

class HoleDot {
  const HoleDot({required this.hole, required this.complete, required this.winner, required this.conceded});
  final int hole;
  final bool complete;
  // 0 or 1 for the side that won the hole; null when halved or not yet played.
  final int? winner;
  // The side that conceded the hole (and so lost it), when one did.
  final int? conceded;
  bool get halved => complete && winner == null;
}

class MatchSummary {
  const MatchSummary({
    required this.sides,
    required this.points,
    required this.settled,
    required this.middle,
    required this.sub,
    required this.leader,
    required this.holes,
    required this.live,
    required this.blocked,
    required this.groupOrder,
  });

  final List<List<String>> sides;
  final List<num> points;
  // True once any part has points: before that the score columns show a dash.
  final bool settled;
  final String middle;
  final String sub;
  final int? leader;
  final List<HoleDot> holes;
  // At least one hole is still to be played.
  final bool live;
  final String? blocked;
  final Object? groupOrder;

  bool involves(String id) => sides.any((s) => s.contains(id));
  int? sideOf(String id) => sides[0].contains(id) ? 0 : (sides[1].contains(id) ? 1 : null);

  static MatchSummary from(Map<String, dynamic> match, MatchSetup setup) {
    List<String> side(int i) => [for (final id in ((match['sides'] as List)[i] as Map)['playerIds'] as List) '$id'];
    final result = match['result'] is Map ? Map<String, dynamic>.from(match['result'] as Map) : null;
    final segments = [for (final s in (result?['segments'] as List?) ?? const []) Map<String, dynamic>.from(s as Map)];
    final pointsRaw = result?['points'] as List?;
    final points = pointsRaw != null && pointsRaw.length == 2 ? [pointsRaw[0] as num, pointsRaw[1] as num] : <num>[0, 0];
    final settled = segments.any((s) => s['points'] != null);
    final holes = [
      for (final h in (result?['holes'] as List?) ?? const [])
        if (h is Map)
          HoleDot(
            hole: (h['hole'] as num).toInt(),
            complete: h['complete'] == true,
            winner: h['winner'] is num ? (h['winner'] as num).toInt() : null,
            conceded: h['conceded'] is num ? (h['conceded'] as num).toInt() : null,
          ),
    ];

    // The part to talk about: the one being played, else one waiting for a decision, else the next, else the last.
    Map<String, dynamic>? active;
    for (final s in segments) {
      if (s['state'] == 'inProgress') {
        active = s;
        break;
      }
    }
    active ??= segments.cast<Map<String, dynamic>?>().firstWhere((s) => s!['state'] == 'unfinished' && s['decision'] == null, orElse: () => null);
    active ??= segments.cast<Map<String, dynamic>?>().firstWhere((s) => s!['state'] == 'notStarted', orElse: () => null);
    final allDone = segments.isNotEmpty && segments.every((s) => s['state'] == 'won' || s['state'] == 'halved' || s['state'] == 'unfinished');
    active ??= segments.isEmpty ? null : segments.last;

    var middle = 'Not started';
    var sub = '';
    int? leader;
    if (match['blocked'] != null) {
      middle = 'Not scored';
    } else if (active != null) {
      final lead = (active['lead'] as num?)?.toInt() ?? 0;
      final thru = (active['thru'] as num?)?.toInt() ?? 0;
      leader = active['leader'] is num ? (active['leader'] as num).toInt() : null;
      final part = setup.three ? _short('${active['key']}') : '';
      String withPart(String tail) => [if (part.isNotEmpty) part, if (tail.isNotEmpty) tail].join(' · ');
      switch (active['state']) {
        case 'inProgress':
          middle = leader == null ? 'A/S' : '$lead UP';
          sub = withPart('thru $thru${active['dormie'] == true ? ' · dormie' : ''}');
        case 'won':
          middle = '${active['margin'] ?? 'Won'}';
          sub = withPart('');
        case 'halved':
          middle = 'Halved';
          sub = withPart('');
        case 'unfinished':
          // The organizer's call, once made: a split point, the point to whoever led, or dropped. Until then, undecided.
          switch (active['decision']) {
            case 'halve':
              middle = 'Split';
              leader = null;
              sub = withPart('after $thru');
            case 'leader':
              middle = leader == null ? 'Split' : '$lead UP';
              sub = withPart('after $thru \u00B7 point to the leader');
            case 'drop':
              middle = 'Dropped';
              leader = null;
              sub = withPart('after $thru');
            default:
              middle = 'Undecided';
              sub = withPart('after $thru');
          }
        default:
          middle = 'Not started';
      }
      if (allDone && setup.three && active['state'] != 'unfinished') {
        middle = 'Final';
        sub = '';
        leader = points[0] == points[1] ? null : (points[0] > points[1] ? 0 : 1);
      }
    }
    final live = holes.any((h) => !h.complete);
    return MatchSummary(
      sides: [side(0), side(1)],
      points: points,
      settled: settled,
      middle: middle,
      sub: sub,
      leader: leader,
      holes: holes,
      live: live && !allDone,
      blocked: match['blocked'] as String?,
      groupOrder: match['groupOrder'],
    );
  }
}

String _short(String key) => switch (key) {
      'front' => 'Front 9',
      'back' => 'Back 9',
      _ => 'Round',
    };

/// The matches a person sees first: their own, then the rest in group order.
List<Map<String, dynamic>> matchesMineFirst(List<Map<String, dynamic>> matches, String uid) {
  bool mine(Map<String, dynamic> m) => [for (var i = 0; i < 2; i++) ...((m['sides'] as List)[i] as Map)['playerIds'] as List].contains(uid);
  // Dart's sort is not stable, so the original position breaks ties.
  final indexed = [for (var i = 0; i < matches.length; i++) (i: i, m: matches[i])];
  indexed.sort((a, b) {
    final byMine = (mine(b.m) ? 1 : 0).compareTo(mine(a.m) ? 1 : 0);
    return byMine != 0 ? byMine : a.i.compareTo(b.i);
  });
  return [for (final e in indexed) e.m];
}
