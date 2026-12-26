// The plain words and numbers the scramble / alternate shot screens use. No Firebase and no widgets, so they are
// unit-tested. The server decides every score, handicap, place and award (functions/src/sideScoreRules.ts and
// sideScores.ts); this only turns its documents into sentences and builds what a phone sends.

/// What a round's one-ball format is set to, or null when the round does not play one.
class SideSetup {
  const SideSetup({
    required this.kind,
    required this.variant,
    required this.allowancePercent,
    required this.shares,
    required this.minDrives,
    required this.credits,
  });

  /// 'scramble' or 'alternateShot'.
  final String kind;

  /// Alternate shot only: 'standard' or 'double' (both partners tee off, then the better ball is played alternately).
  final String variant;
  final int allowancePercent;

  /// Scramble: the handicap shares by side size (2, 3, 4), lowest handicap first.
  final Map<int, List<int>> shares;
  final int minDrives;
  final bool credits;

  bool get isScramble => kind == 'scramble';
}

const defaultScrambleShares = <int, List<int>>{
  2: [35, 15],
  3: [30, 20, 10],
  4: [25, 20, 15, 10],
};

Map? _sideFormat(Map<String, dynamic>? round) {
  for (final f in (round?['formats'] as List?) ?? const []) {
    if (f is Map && (f['formatId'] == 'scramble' || f['formatId'] == 'alternateShot')) return f;
  }
  return null;
}

bool sideFormatOn(Map<String, dynamic>? round) => _sideFormat(round) != null;

SideSetup? sideSetupOf(Map<String, dynamic>? round) {
  final f = _sideFormat(round);
  if (f == null) return null;
  final c = f['config'] is Map ? f['config'] as Map : const {};
  int n(Object? v, int d) => v is num ? v.toInt() : d;
  final shares = <int, List<int>>{for (final e in defaultScrambleShares.entries) e.key: [...e.value]};
  final raw = c['shares'];
  if (raw is Map) {
    for (final size in [2, 3, 4]) {
      final list = raw['$size'];
      if (list is List && list.length == size) shares[size] = [for (final v in list) (v as num).toInt()];
    }
  }
  return SideSetup(
    kind: '${f['formatId']}',
    variant: c['variant'] == 'double' ? 'double' : 'standard',
    allowancePercent: n(c['allowancePercent'], 50),
    shares: shares,
    minDrives: n(c['minDrives'], 0),
    credits: c['credits'] != false,
  );
}

String sideFormatName(SideSetup s) => s.isScramble ? 'Scramble' : (s.variant == 'double' ? 'Double alternate shot' : 'Alternate shot');

String sideFormatLine(SideSetup s) {
  if (s.isScramble) {
    final two = s.shares[2]!.join('% + ');
    return 'One ball per side, the best shot each time. Net handicap: $two% for two players (lowest first), 30/20/10 for three, 25/20/15/10 for four'
        '${s.minDrives > 0 ? ' · each player\'s drive used at least ${s.minDrives} time${s.minDrives == 1 ? '' : 's'}' : ''}'
        '${s.credits ? ' · keeps track of whose shot was used' : ''}.';
  }
  return s.variant == 'double'
      ? 'One score per side. Both partners tee off, then the better ball is played alternately. Net handicap: ${s.allowancePercent}% of the two handicaps added together.'
      : 'One ball per side, partners alternate shots. Net handicap: ${s.allowancePercent}% of the two handicaps added together.';
}

/// The `formats` list for a round that plays this one-ball format. It is the whole list: there are no individual scores to
/// run stroke play, Stableford or best ball on.
List<Map<String, Object?>> sideFormatsFor(String kind, Map<String, Object?> config) => [
  {'formatId': kind, 'config': config},
];

/// Back to the ordinary round.
List<Map<String, Object?>> sideFormatsOff() => [
  {'formatId': 'strokePlay'},
];

// ---- Whose shot was used ---------------------------------------------------------------------------------------------

/// The shot credits being picked for one hole of one side.
class CreditsDraft {
  CreditsDraft({this.drive, this.approach, this.putt, List<String>? extras, this.droveGreen = false}) : extras = extras ?? [];

  String? drive;
  String? approach;
  String? putt;
  List<String> extras;
  bool droveGreen;

  bool get isEmpty => drive == null && approach == null && putt == null && extras.isEmpty;

  /// How many different shots are named (a drive that reached the green is one shot). Never more than the strokes.
  int get shotCount => (drive != null ? 1 : 0) + (approach != null && !droveGreen ? 1 : 0) + (putt != null ? 1 : 0) + extras.length;

  CreditsDraft copy() => CreditsDraft(drive: drive, approach: approach, putt: putt, extras: [...extras], droveGreen: droveGreen);

  /// What goes in the submission, or null when nothing is picked.
  Map<String, Object?>? toMap() {
    if (isEmpty) return null;
    return {
      if (drive != null) 'drive': drive,
      if (droveGreen && drive != null) 'droveGreen': true,
      if (!droveGreen && approach != null) 'approach': approach,
      if (putt != null) 'putt': putt,
      if (extras.isNotEmpty) 'extras': extras,
    };
  }

  /// Same picks as [other]?
  bool sameAs(CreditsDraft other) =>
      drive == other.drive && approach == other.approach && putt == other.putt && droveGreen == other.droveGreen && extras.join(',') == other.extras.join(',');
}

CreditsDraft creditsFromMap(Object? raw) {
  if (raw is! Map) return CreditsDraft();
  return CreditsDraft(
    drive: raw['drive'] as String?,
    approach: raw['droveGreen'] == true ? (raw['drive'] as String?) : raw['approach'] as String?,
    putt: raw['putt'] as String?,
    extras: [for (final e in (raw['extras'] as List?) ?? const []) '$e'],
    droveGreen: raw['droveGreen'] == true,
  );
}

/// The rows of the credits card for a hole, in order. A par 3 has no drive; a drive that reached the green is one row.
List<String> creditSlots(int par, {required bool droveGreen}) {
  if (par == 3) return const ['approach', 'putt'];
  return droveGreen ? const ['drive', 'putt'] : const ['drive', 'approach', 'putt'];
}

String creditSlotLabel(String slot, {required bool droveGreen}) => switch (slot) {
  'drive' => droveGreen ? 'Drove the green' : 'Drive',
  'approach' => 'Approach',
  'putt' => 'Putt (holed)',
  _ => slot,
};

/// A short par 4 that a long hitter can reach off the tee: the "drove the green" button is shown up front there.
bool shortHole(int par, int? yards) => par == 4 && yards != null && yards < 330;

/// "Jake drive, Sam approach, Sam putt" for a hole's credits (names are looked up by [name]).
String creditsSummary(CreditsDraft c, String Function(String id) name) {
  final parts = <String>[
    if (c.drive != null) c.droveGreen ? '${name(c.drive!)} drove the green' : '${name(c.drive!)} drive',
    if (c.approach != null && !c.droveGreen) '${name(c.approach!)} approach',
    if (c.putt != null) '${name(c.putt!)} putt',
    for (final e in c.extras) '${name(e)} other shot',
  ];
  return parts.join(', ');
}

// ---- The board and the awards ------------------------------------------------------------------------------------

/// The side's playing handicap as the server worked it out, or null when the board has not got it.
int? sideHandicapOf(Map? standings, String sideId) {
  for (final raw in (standings?['rows'] as List?) ?? const []) {
    if (raw is Map && raw['sideId'] == sideId) return (raw['handicap'] as num?)?.toInt();
  }
  return null;
}

class AwardLine {
  const AwardLine(this.title, this.text);

  final String title;
  final String text;
}

String _names(Object? ids, String Function(String id) name) {
  final list = [for (final id in (ids as List?) ?? const []) name('$id')];
  if (list.length <= 1) return list.join();
  return '${list.sublist(0, list.length - 1).join(', ')} and ${list.last}';
}

String _plural(int n, String one, [String? many]) => '$n ${n == 1 ? one : (many ?? '${one}s')}';

/// The award lines of one side, or (with no [sideId]) across the whole field. Empty when there is nothing to say yet.
List<AwardLine> awardLines(Map? awards, String Function(String id) name, {String? sideId}) {
  final Object? group;
  if (sideId == null) {
    group = awards == null ? null : awards['field'];
  } else {
    final bySide = awards == null ? null : awards['bySide'];
    group = bySide is Map ? bySide[sideId] : null;
  }
  if (group is! Map) return const [];
  final Map awardSet = group;
  final out = <AwardLine>[];
  void add(String key, String title, String Function(int count) text) {
    final w = awardSet[key];
    if (w is! Map) return;
    final count = (w['count'] as num?)?.toInt() ?? 0;
    out.add(AwardLine(title, '${_names(w['playerIds'], name)} · ${text(count)}'));
  }

  add('mvp', 'MVP', (n) => '${_plural(n, 'shot')} used');
  add('bigStick', 'Big stick', (n) => '${_plural(n, 'drive')} used');
  add('seedPlanter', 'Seed planter', (n) => '${_plural(n, 'approach shot')} used');
  add('putter', 'The Putter', (n) => '${_plural(n, 'putt')} used');
  add('vibes', 'Vibes guy', (n) => n == 0 ? 'no shots used' : 'only ${_plural(n, 'shot')} used');
  add('birdieMaker', 'Birdie maker', (n) => '${_plural(n, 'shot')} used on birdie holes');
  add('witnessProtection', 'Witness protection', (n) => '$n holes in a row without a shot used');
  return out;
}

/// Even Steven, across the field: the side whose players' shots were spread most evenly.
String? evenStevenLine(Map? awards, String Function(String sideId) sideName) {
  final e = awards?['evenSteven'];
  if (e is! Map) return null;
  final ids = [for (final id in (e['sideIds'] as List?) ?? const []) sideName('$id')];
  if (ids.isEmpty) return null;
  final gap = (e['gap'] as num?)?.toInt() ?? 0;
  return '${ids.join(' and ')} · ${gap == 0 ? 'everyone used exactly the same number of shots' : 'no more than ${_plural(gap, 'shot')} between the most and fewest used'}';
}

String _scoreWord(int toPar, int strokes) {
  if (strokes == 1) return 'hole in one';
  return switch (toPar) {
    -1 => 'birdie',
    -2 => 'eagle',
    -3 => 'albatross',
    _ => 'score ${toPar > 0 ? '+' : ''}$toPar',
  };
}

/// "Hole 7, par 5: eagle. Sam's drive, Jake's approach and Mike's putt." for a story of the board (or the feed).
String storyLine(Map story, String Function(String id) name) {
  final credits = creditsFromMap(story['credits']);
  final hole = (story['hole'] as num?)?.toInt();
  final par = (story['par'] as num?)?.toInt();
  final strokes = (story['strokes'] as num?)?.toInt() ?? 0;
  final toPar = (story['toPar'] as num?)?.toInt() ?? (par == null ? 0 : strokes - par);
  final shots = <String>[
    if (credits.drive != null) credits.droveGreen ? "${name(credits.drive!)}'s drive found the green" : "${name(credits.drive!)}'s drive",
    if (credits.approach != null && !credits.droveGreen) "${name(credits.approach!)}'s approach",
    if (credits.putt != null) "${name(credits.putt!)}'s putt",
    for (final e in credits.extras) "${name(e)}'s other shot",
  ];
  final list = shots.length <= 1 ? shots.join() : '${shots.sublist(0, shots.length - 1).join(', ')} and ${shots.last}';
  return 'Hole $hole${par == null ? '' : ', par $par'}: ${_scoreWord(toPar, strokes)}.${list.isEmpty ? '' : ' $list.'}';
}

class DriveLine {
  const DriveLine(this.text, this.state);

  final String text;

  /// 'ok', 'tight' (must drive every hole left) or 'short' (can no longer reach the minimum).
  final String state;
}

/// The minimum-drives count for one side: who has used how many, and who is behind.
List<DriveLine> driveLines(Map? standings, String sideId, String Function(String id) name, int minDrives) {
  final list = ((standings?['drives'] as Map?)?[sideId] as List?) ?? const [];
  return [
    for (final raw in list)
      if (raw is Map)
        DriveLine(
          switch ('${raw['state']}') {
            'short' => '${name('${raw['playerId']}')}: ${raw['used']} of $minDrives drives, only ${_plural((raw['remaining'] as num?)?.toInt() ?? 0, 'hole')} left. Out of reach.',
            'tight' => '${name('${raw['playerId']}')}: ${raw['used']} of $minDrives drives. Must drive on every hole left (${raw['remaining']}).',
            _ => '${name('${raw['playerId']}')}: ${raw['used']} of $minDrives drives.',
          },
          '${raw['state']}',
        ),
  ];
}

/// Players of the group who are on no side (they cannot be scored for until the organizer puts them on one).
List<String> playersWithoutSide(List<String> playerIds, Object? sides) {
  final onASide = <String>{
    for (final s in (sides as List?) ?? const [])
      if (s is Map) for (final id in (s['playerIds'] as List?) ?? const []) '$id',
  };
  return [for (final id in playerIds) if (!onASide.contains(id)) id];
}

/// "Jake & Sam".
String sideTitle(Iterable<String> names) => names.join(' & ');
