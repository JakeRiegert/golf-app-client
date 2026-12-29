import 'round_mode/rm_model.dart' show ScoreTone, allocateStrokes, scoreLabel;
import 'scoring_helpers.dart' show ScoreRow;
import 'skins_tracker_model.dart';

// What happened on each skins hole in golf's own words: the winner's gross score and what it is called, the handicap
// strokes that made it a net win, the tie a low gross broke, the carry. No Firebase and no widgets (unit-tested). The
// server decides who won; this only adds the scores behind that answer from what the phone already has.

class PlayerHole {
  const PlayerHole({required this.id, required this.gross, required this.pickup, required this.strokes});
  final String id;
  final int gross;
  final bool pickup;
  // Handicap strokes received on this hole (0 in a gross game or with no handicap).
  final int strokes;
  int get net => gross - strokes;
}

class HoleStory {
  const HoleStory({required this.par, required this.byPlayer});
  final int par;
  final Map<String, PlayerHole> byPlayer;
}

/// Everyone's gross, strokes received and net on every hole in play. [net] false means a gross game (no strokes).
Map<int, HoleStory> buildHoleStories({
  required List<int> holes,
  required int Function(int hole) parOf,
  required int? Function(int hole) strokeIndexOf,
  required Map<String, int> playingHandicaps,
  required Map<String, Map<int, ScoreRow>> latest,
  required bool net,
}) {
  final indexes = [for (final h in holes) strokeIndexOf(h) ?? h];
  final received = <String, List<int>>{
    if (net)
      for (final e in playingHandicaps.entries) e.key: allocateStrokes(e.value, indexes),
  };
  final stories = <int, HoleStory>{};
  for (var at = 0; at < holes.length; at++) {
    final hole = holes[at];
    final players = <String, PlayerHole>{};
    for (final entry in latest.entries) {
      final row = entry.value[hole];
      if (row == null) continue;
      players[entry.key] = PlayerHole(id: entry.key, gross: row.strokes, pickup: row.isPickup, strokes: received[entry.key]?[at] ?? 0);
    }
    stories[hole] = HoleStory(par: parOf(hole), byPlayer: players);
  }
  return stories;
}

enum HoleKind { won, tied, none, open }

class HoleVerdict {
  const HoleVerdict({
    required this.kind,
    required this.hole,
    required this.par,
    required this.winnerId,
    required this.winner,
    required this.skins,
    required this.grossBreak,
    required this.carries,
    required this.others,
    required this.carriedFrom,
    required this.nextHole,
    required this.waitingOn,
    required this.leaders,
    required this.score,
    required this.waitingForEarlier,
    required this.cutShort,
  });

  final HoleKind kind;
  final int hole;
  final int? par;
  final String? winnerId;
  // The winner's own numbers on the hole, when the scores are known.
  final PlayerHole? winner;
  final int skins;
  final bool grossBreak;
  final bool carries;
  // The players who tied the winner's net score (when a low gross broke it), or the tied players on a tied hole.
  final List<PlayerHole> others;
  // The earlier holes whose skins rode into this one.
  final List<int> carriedFrom;
  final int? nextHole;
  final int waitingOn;
  // Ids leading so far on an open hole.
  final List<String> leaders;
  final int? score;
  final bool waitingForEarlier;
  final bool cutShort;

  /// The gross score's name when it is worth a tag: Birdie, Eagle, Albatross, Ace (not par or worse).
  String? get grossTerm {
    final w = winner;
    final p = par;
    if (w == null || p == null) return null;
    final label = scoreLabel(w.gross, p);
    return label.tone == ScoreTone.great ? label.text : null;
  }

  /// "Birdie" when a stroke turned a par into a net birdie: only said when strokes were received.
  String? get netTerm {
    final w = winner;
    final p = par;
    if (w == null || p == null || w.strokes <= 0) return null;
    return scoreLabel(w.net, p).text;
  }
}

HoleVerdict verdictFor(SkinHole h, {required HoleStory? story, required List<SkinHole> all, required int index}) {
  PlayerHole? on(String id) => story?.byPlayer[id];
  // Walk back over holes whose skin rode on, to name where this hole's extra skins came from.
  final carried = <int>[];
  for (var i = index - 1; i >= 0; i--) {
    final p = all[i];
    if (p.carries && !p.won) {
      carried.insert(0, p.hole);
    } else {
      break;
    }
  }
  final next = index + 1 < all.length ? all[index + 1].hole : null;
  var others = <PlayerHole>[];
  final winner = h.won ? on(h.winnerId!) : null;
  if (h.won && h.grossBreak && winner != null && story != null) {
    others = [
      for (final p in story.byPlayer.values)
        if (p.id != winner.id && !p.pickup && p.net == winner.net) p,
    ]..sort((a, b) => a.gross.compareTo(b.gross));
  } else if (h.status == 'tied' && story != null) {
    others = [for (final id in h.leaders) ?on(id)];
  }
  final kind = switch (h.status) {
    'won' => HoleKind.won,
    'tied' => HoleKind.tied,
    'none' => HoleKind.none,
    _ => HoleKind.open,
  };
  return HoleVerdict(
    kind: kind,
    hole: h.hole,
    par: story?.par,
    winnerId: h.winnerId,
    winner: winner,
    skins: h.skins,
    grossBreak: h.grossBreak,
    carries: h.carries,
    others: others,
    carriedFrom: h.won ? carried : const [],
    nextHole: next,
    waitingOn: h.waitingOn,
    leaders: h.leaders,
    score: h.score,
    waitingForEarlier: h.waitingForEarlier,
    cutShort: h.cutShort,
  );
}
