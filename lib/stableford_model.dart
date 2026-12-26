import 'leaderboard_model.dart' show finalLine;

// The plain words the Stableford screens show. No Firebase and no widgets, so they are unit-tested. The server decides
// every point and every place (functions/src/stablefordRules.ts); this only turns its documents into sentences.

/// What a round's Stableford format is set to (the `config` of its `stableford` entry in `round.formats`), or null
/// when the round does not play Stableford.
class StablefordSetup {
  const StablefordSetup({required this.worse, required this.bogey, required this.par, required this.birdie, required this.eagle, required this.albatross, required this.net, required this.addHandicap, required this.highMin, required this.highPoints});

  final int worse, bogey, par, birdie, eagle, albatross;
  final bool net;
  final bool addHandicap;
  // The high-handicap rule: at or above [highMin] a holed-out double bogey is worth [highPoints]. Null: no rule.
  final int? highMin;
  final int? highPoints;
}

Map? _stablefordFormat(Map<String, dynamic>? round) {
  for (final f in (round?['formats'] as List?) ?? const []) {
    if (f is Map && f['formatId'] == 'stableford') return f;
  }
  return null;
}

bool stablefordOn(Map<String, dynamic>? round) => _stablefordFormat(round) != null;

StablefordSetup? stablefordSetupOf(Map<String, dynamic>? round) {
  final f = _stablefordFormat(round);
  if (f == null) return null;
  final c = f['config'] is Map ? f['config'] as Map : const {};
  final p = c['points'] is Map ? c['points'] as Map : const {};
  int n(Object? v, int d) => v is num ? v.toInt() : d;
  final high = c['highHandicap'];
  return StablefordSetup(
    worse: n(p['worse'], 0),
    bogey: n(p['bogey'], 2),
    par: n(p['par'], 3),
    birdie: n(p['birdie'], 5),
    eagle: n(p['eagle'], 8),
    albatross: n(p['albatross'], 11),
    net: c['scoring'] == 'net',
    addHandicap: c['addHandicap'] != false,
    highMin: high is Map ? n(high['min'], 19) : null,
    highPoints: high is Map ? n(high['doubleBogeyPoints'], 1) : null,
  );
}

/// "Gross, no stroke holes · handicap added · bogey 2, par 3, birdie 5, eagle 8, double eagle 11 · handicap 19+: a holed-out double bogey is 1".
String stablefordLine(StablefordSetup s) {
  final parts = <String>[
    s.net ? 'Net (handicap strokes count)' : 'Gross, no stroke holes',
    if (s.addHandicap) 'handicap added to the points',
    'double bogey or worse ${s.worse}, bogey ${s.bogey}, par ${s.par}, birdie ${s.birdie}, eagle ${s.eagle}, double eagle ${s.albatross}',
    if (s.highMin != null) 'handicap ${s.highMin}+: a holed-out double bogey is ${s.highPoints}',
  ];
  return parts.join(' · ');
}

/// The presets the setup dialog offers, as the `config` the server takes.
const Map<String, String> stablefordPresets = {
  'club': 'Club format (gross, handicap added, 0/2/3/5/8/11)',
  'standard': 'Standard (net, 0/1/2/3/4/5)',
  'modified': 'Modified (net, -3/-1/0/2/5/8)',
};

class StablefordEntry {
  const StablefordEntry({required this.playerId, required this.thru, required this.points, required this.handicap, required this.total, required this.rank, required this.tied, required this.incomplete, required this.needsHandicap, required this.withdrawn});

  final String playerId;
  final int thru;
  final int points;
  final int handicap;
  final int? total;
  final int? rank;
  final bool tied;
  final bool incomplete;
  final bool needsHandicap;
  final bool withdrawn;
}

/// The rows of a round's or the tournament's Stableford document, in the server's order (best first).
List<StablefordEntry> stablefordEntries(Map? standings) {
  final out = <StablefordEntry>[];
  for (final raw in (standings?['rows'] as List?) ?? const []) {
    if (raw is! Map) continue;
    int n(Object? v) => v is num ? v.toInt() : 0;
    out.add(StablefordEntry(
      playerId: '${raw['playerId']}',
      thru: n(raw['thru']),
      points: n(raw['points']),
      handicap: n(raw['handicap']),
      total: raw['total'] is num ? (raw['total'] as num).toInt() : null,
      rank: raw['rank'] is num ? (raw['rank'] as num).toInt() : null,
      tied: raw['tied'] == true,
      incomplete: raw['incomplete'] == true,
      needsHandicap: raw['needsHandicap'] == true,
      withdrawn: raw['withdrawn'] == true,
    ));
  }
  return out;
}

/// "1", "T2", "-" for a player with no position, "Inc" for a card marked incomplete.
String stablefordPos(StablefordEntry e) {
  if (e.incomplete) return 'Inc';
  if (e.rank == null) return '-';
  return '${e.tied ? 'T' : ''}${e.rank}';
}

/// The line under the title: what the board is and how far it has got.
String stablefordStatus(Map? standings) {
  if (standings == null) return 'No scores yet.';
  if (standings['ended'] == true) return finalLine(standings);
  return 'Provisional: the handicap is added from the start, so the order settles as players finish.';
}
