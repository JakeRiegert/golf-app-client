// Small pure helpers for round mode: no Flutter, no Firebase, so they are unit tested.

enum ScoreTone { great, par, bad }

/// What a score on a hole is called, and whether it is good news: "Birdie", "Par", "Bogey"...
({String text, ScoreTone tone}) scoreLabel(int strokes, int par) {
  if (strokes == 1) return (text: 'Ace', tone: ScoreTone.great);
  final diff = strokes - par;
  if (diff <= -3) return (text: 'Albatross', tone: ScoreTone.great);
  if (diff == -2) return (text: 'Eagle', tone: ScoreTone.great);
  if (diff == -1) return (text: 'Birdie', tone: ScoreTone.great);
  if (diff == 0) return (text: 'Par', tone: ScoreTone.par);
  if (diff == 1) return (text: 'Bogey', tone: ScoreTone.bad);
  if (diff == 2) return (text: 'Double', tone: ScoreTone.bad);
  return (text: '+$diff', tone: ScoreTone.bad);
}

/// The mark a scorecard puts around a score: a circle for a birdie, two for an eagle or better, a box for a bogey,
/// two boxes for a double bogey or worse, nothing for par.
enum ScoreMarkShape { none, circle, doubleCircle, square, doubleSquare }

ScoreMarkShape markFor(int strokes, int par) {
  final diff = strokes - par;
  if (strokes == 1 || diff <= -2) return ScoreMarkShape.doubleCircle;
  if (diff == -1) return ScoreMarkShape.circle;
  if (diff == 0) return ScoreMarkShape.none;
  if (diff == 1) return ScoreMarkShape.square;
  return ScoreMarkShape.doubleSquare;
}

/// The number a stepper shows after a tap. A player with no score yet starts at par on the first tap, either way.
int? stepScore(int? current, int par, int delta, {required int max}) {
  if (current == null) return par.clamp(1, max);
  return (current + delta).clamp(1, max);
}

/// How many handicap strokes a player with this playing handicap gets on each hole in play, given each hole's stroke
/// index (1 = hardest) in play order. The same rule the server uses for net scores: the hardest holes get the extra
/// strokes first, a handicap over the number of holes wraps around (2 on the hardest), and a plus handicap gives
/// strokes back on the easiest holes.
List<int> allocateStrokes(int playingHcp, List<int> strokeIndexes) {
  final n = strokeIndexes.length;
  if (n == 0) return [];
  final order = List<int>.generate(n, (i) => i)..sort((a, b) => strokeIndexes[a] != strokeIndexes[b] ? strokeIndexes[a].compareTo(strokeIndexes[b]) : a.compareTo(b));
  final rank = List<int>.filled(n, 0);
  for (var pos = 0; pos < n; pos++) {
    rank[order[pos]] = pos + 1;
  }
  final amount = playingHcp.abs();
  final base = amount ~/ n;
  final remainder = amount % n;
  return [
    for (final r in rank)
      playingHcp >= 0 ? base + (r <= remainder ? 1 : 0) : -(base + (r > n - remainder ? 1 : 0)),
  ];
}

/// The score to expect on a hole: par plus the handicap strokes the player gets there (a 15 handicap expects a bogey on
/// the 15 hardest holes), kept within 1 and the round's maximum. Par when the player has no handicap.
int expectedScore({required int par, required int strokes, required int max}) => (par + strokes).clamp(1, max);

/// Cuts the holes in play into the halves a paper card prints: the first nine (OUT) and the rest (IN). A round of nine
/// or fewer holes is a single table.
List<List<int>> splitNines(List<int> holes) {
  if (holes.length <= 9) return [holes];
  return [holes.sublist(0, 9), holes.sublist(9)];
}

/// A short name for a narrow column: the first word, at most 7 letters.
String shortName(String full) {
  final first = full.trim().split(RegExp(r'\s+')).first;
  return first.length <= 7 ? first : first.substring(0, 7);
}

/// "Front 9", "Back 9" or "18 holes" for the line under the round's title.
String holesLine(int firstHole, int holesPlanned) {
  if (holesPlanned == 9 && firstHole == 1) return 'Front 9';
  if (holesPlanned == 9 && firstHole == 10) return 'Back 9';
  return '$holesPlanned holes';
}

/// A player's line on a scorecard card: "+2 thru 7", "E thru 3", or "No score yet".
String thruLine(int holesPlayed, int strokes, int parOfPlayed) {
  if (holesPlayed == 0) return 'No score yet';
  final diff = strokes - parOfPlayed;
  final toPar = diff == 0 ? 'E' : (diff > 0 ? '+$diff' : '$diff');
  return '$toPar thru $holesPlayed';
}
