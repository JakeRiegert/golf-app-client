import 'skins_tracker_model.dart';

// The skins money across a whole event as one line: every round's holes laid end to end, and at the start of each round
// the line drops by that round's entry (so a player who does not win hole 1 is five dollars lower than they finished the
// last round). No Firebase and no widgets (unit-tested).

class EventRound {
  const EventRound({required this.number, required this.tracker});
  final int number;
  final SkinsTracker tracker;
}

class EventSkins {
  const EventSkins({
    required this.rounds,
    required this.series,
    required this.xs,
    required this.dashed,
    required this.dividers,
    required this.rings,
    required this.roundNet,
    required this.moneyKnown,
    required this.skinsBy,
  });

  final List<EventRound> rounds;
  // Per player, a value at every point: each round's first point (after its entry) and one after each hole.
  final Map<String, List<double>> series;
  // Where each point sits along the bottom, in holes from the start of the event.
  final List<double> xs;
  // For each stretch between two points: true when it covers a hole still waiting on scores.
  final List<bool> dashed;
  // The start of each round, for the divider and its label.
  final List<({double x, String label})> dividers;
  // The point index at the start of each round: where a buy-in is paid.
  final List<int> rings;
  // Each player's net for each round (cents, or skins when money is not known); null when they were not in that round.
  final Map<String, List<double?>> roundNet;
  final bool moneyKnown;
  final Map<String, int> skinsBy;

  /// Which round and hole a point on the line is (null for a round's starting point).
  ({int round, int hole})? eventPoint(int point) {
    if (point < 1 || point >= xs.length) return null;
    var k = rings.length - 1;
    while (k > 0 && rings[k] > point - 1) {
      k--;
    }
    final hole = point - rings[k];
    if (hole < 1 || hole > rounds[k].tracker.holes.length) return null;
    return (round: rounds[k].number, hole: rounds[k].tracker.holes[hole - 1].hole);
  }

  List<String> get order {
    final ids = series.keys.toList();
    ids.sort((a, b) {
      final byValue = series[b]!.last.compareTo(series[a]!.last);
      return byValue != 0 ? byValue : a.compareTo(b);
    });
    return ids;
  }

  double finalOf(String id) => series[id]?.last ?? 0;

  factory EventSkins.from(List<EventRound> rounds) {
    final moneyKnown = rounds.isNotEmpty && rounds.every((r) => r.tracker.moneyKnown);
    final ids = {for (final r in rounds) ...r.tracker.series.keys};
    final series = {for (final id in ids) id: <double>[]};
    final roundNet = {for (final id in ids) id: <double?>[]};
    final skinsBy = <String, int>{};
    final xs = <double>[];
    final dashed = <bool>[];
    final dividers = <({double x, String label})>[];
    final rings = <int>[];
    var offset = 0;
    var base = {for (final id in ids) id: 0.0};
    for (var k = 0; k < rounds.length; k++) {
      final t = rounds[k].tracker;
      final n = t.holes.length;
      dividers.add((x: offset.toDouble(), label: 'Round ${rounds[k].number}'));
      rings.add(xs.length);
      if (k > 0) dashed.add(false); // the drop between two rounds is the entry, never a guess
      for (var j = 0; j < n; j++) {
        dashed.add(t.holes[j].waiting);
      }
      for (var j = 0; j <= n; j++) {
        xs.add((offset + j).toDouble());
      }
      for (final id in ids) {
        final s = t.series[id];
        if (s == null) {
          series[id]!.addAll(List.filled(n + 1, base[id]!));
          roundNet[id]!.add(null);
        } else {
          series[id]!.addAll([for (final v in s) base[id]! + v]);
          roundNet[id]!.add(s.last);
          base[id] = base[id]! + s.last;
        }
      }
      t.skinsBy.forEach((id, c) => skinsBy[id] = (skinsBy[id] ?? 0) + c);
      offset += n;
    }
    return EventSkins(rounds: rounds, series: series, xs: xs, dashed: dashed, dividers: dividers, rings: rings, roundNet: roundNet, moneyKnown: moneyKnown, skinsBy: skinsBy);
  }
}
