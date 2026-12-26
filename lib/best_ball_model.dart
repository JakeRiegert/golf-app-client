import 'leaderboard_model.dart' show finalLine, toParText;

// The plain words the best ball screens show. No Firebase and no widgets, so they are unit-tested. The server decides
// every score and every place (functions/src/bestBallRules.ts); this only turns its documents into sentences.

/// What a round's best ball format is set to, or null when the round does not play it.
class BestBallSetup {
  const BestBallSetup({required this.count, required this.allowancePercent});

  /// How many of a side's balls count on each hole.
  final int count;
  final int allowancePercent;
}

Map? _bestBallFormat(Map<String, dynamic>? round) {
  for (final f in (round?['formats'] as List?) ?? const []) {
    if (f is Map && f['formatId'] == 'bestBall') return f;
  }
  return null;
}

bool bestBallOn(Map<String, dynamic>? round) => _bestBallFormat(round) != null;

BestBallSetup? bestBallSetupOf(Map<String, dynamic>? round) {
  final f = _bestBallFormat(round);
  if (f == null) return null;
  final c = f['config'] is Map ? f['config'] as Map : const {};
  int n(Object? v, int d) => v is num ? v.toInt() : d;
  return BestBallSetup(count: n(c['count'], 1), allowancePercent: n(c['allowancePercent'], 85));
}

String bestBallLine(BestBallSetup s) =>
    'Each side adds up its ${s.count == 1 ? 'best ball' : 'best ${s.count} balls'} on every hole · net uses ${s.allowancePercent}% of each player\'s handicap.';

/// The `formats` list to send when one format is turned on (with its [config]) or off (null), keeping the others.
/// Stroke play is always part of it.
List<Map<String, Object?>> formatsWith(Map<String, dynamic>? round, String formatId, Map<String, Object?>? config) {
  final out = <Map<String, Object?>>[
    {'formatId': 'strokePlay'},
  ];
  for (final f in (round?['formats'] as List?) ?? const []) {
    if (f is! Map) continue;
    final id = '${f['formatId']}';
    if (id == 'strokePlay' || id == formatId) continue;
    out.add({'formatId': id, if (f['config'] is Map) 'config': Map<String, Object?>.from(f['config'] as Map)});
  }
  if (config != null) out.add({'formatId': formatId, 'config': config});
  return out;
}

/// How a tie is broken, as the setup offers it.
const Map<String, String> tiebreakChoices = {
  'hardestHoles': 'Hardest holes (best score on the #1 handicap hole, then #2, and so on)',
  'countback': 'Countback (the last half of the holes, then a third, a sixth, the last hole)',
  'none': 'No tie-break (ties stay tied)',
};

String tiebreakLine(Object? value) => switch (value) {
  'hardestHoles' => 'Ties: the better score on the hardest holes (#1 handicap hole first).',
  'countback' => 'Ties: countback on the last holes.',
  _ => 'Ties stay tied.',
};

class BestBallView {
  const BestBallView({required this.total, required this.toPar, required this.rank, required this.tied});

  final int total;
  final int toPar;
  final int? rank;
  final bool tied;
}

class BestBallEntry {
  const BestBallEntry({required this.sideId, required this.groupId, required this.playerIds, required this.thru, required this.gross, required this.net});

  final String sideId;
  final String groupId;
  final List<String> playerIds;
  final int thru;
  final BestBallView? gross;
  final BestBallView? net;

  BestBallView? view(bool netView) => netView ? net : gross;
}

/// The rows of a round's best ball document, in the server's order (best gross first).
List<BestBallEntry> bestBallEntries(Map? standings) {
  final out = <BestBallEntry>[];
  BestBallView? view(Object? raw) {
    if (raw is! Map) return null;
    return BestBallView(
      total: (raw['total'] as num?)?.toInt() ?? 0,
      toPar: (raw['toPar'] as num?)?.toInt() ?? 0,
      rank: raw['rank'] is num ? (raw['rank'] as num).toInt() : null,
      tied: raw['tied'] == true,
    );
  }

  for (final raw in (standings?['rows'] as List?) ?? const []) {
    if (raw is! Map) continue;
    out.add(BestBallEntry(
      sideId: '${raw['sideId']}',
      groupId: '${raw['groupId']}',
      playerIds: [for (final id in (raw['playerIds'] as List?) ?? const []) '$id'],
      thru: (raw['thru'] as num?)?.toInt() ?? 0,
      gross: view(raw['gross']),
      net: view(raw['net']),
    ));
  }
  return out;
}

/// The entries ordered for one view: ranked sides first by place, the rest after, in the server's order.
List<BestBallEntry> bestBallOrdered(List<BestBallEntry> entries, {required bool net}) {
  final indexed = [for (var i = 0; i < entries.length; i++) (i, entries[i])];
  indexed.sort((a, b) {
    final ra = a.$2.view(net)?.rank ?? 1 << 30;
    final rb = b.$2.view(net)?.rank ?? 1 << 30;
    return ra != rb ? ra.compareTo(rb) : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

String bestBallPos(BestBallEntry e, {required bool net}) {
  final v = e.view(net);
  if (v?.rank == null) return '-';
  return '${v!.tied ? 'T' : ''}${v.rank}';
}

String bestBallScore(BestBallEntry e, {required bool net}) {
  final v = e.view(net);
  return v == null ? '-' : toParText(v.toPar);
}

/// Players who had no handicap and played as scratch, from the document.
List<String> bestBallScratch(Map? standings) => [for (final id in (standings?['scratch'] as List?) ?? const []) '$id'];

String bestBallStatus(Map? standings) {
  if (standings == null) return 'No scores yet.';
  if (standings['ended'] == true) return finalLine(standings);
  return 'Provisional: a hole counts once everyone still playing on the side has a score on it.';
}

/// The warning the organizer and the players involved see ahead of the round: who has no handicap and will play as scratch.
/// [names] maps a player id to a name; [withoutHandicap] are the ids on the round's roster with no handicap set.
String noHandicapWarning(List<String> withoutHandicap, String Function(String id) names, {String? me}) {
  if (withoutHandicap.isEmpty) return '';
  final mine = me != null && withoutHandicap.contains(me);
  final others = [for (final id in withoutHandicap) if (id != me) names(id)];
  if (mine && others.isEmpty) return 'You have no handicap set, so you will play as scratch (0). Add yours before the round starts, or the other players will get strokes you do not.';
  if (mine) return 'You and ${others.join(', ')} have no handicap set and will play as scratch (0). Add yours before the round starts.';
  return '${others.join(', ')} ${others.length == 1 ? 'has' : 'have'} no handicap set and will play as scratch (0) in this handicapped event.';
}

/// The ids of the players with no handicap, from (id, handicap) pairs of the roster.
List<String> noHandicapIds(Iterable<(String, Object?)> roster) => [for (final (id, handicap) in roster) if (handicap is! num) id];
