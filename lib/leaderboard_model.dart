// Reading the round's leaderboard document (tournaments/{id}/rounds/{rid}/standings/strokePlay) for the screen. Plain
// Dart, no Flutter, so it is unit tested. The server decides every number and every rank (docs/rounds-data-model.md,
// section 7, R3); this only picks which of the two boards (gross or net) to show and in what order.

enum LeaderboardView { gross, net }

class LeaderboardEntry {
  const LeaderboardEntry({
    required this.playerId,
    required this.thru,
    required this.total,
    required this.toPar,
    required this.rank,
    required this.tied,
    required this.playingHandicap,
    required this.assumed,
    required this.noHandicap,
    required this.withdrawn,
    required this.pickups,
    required this.incomplete,
    required this.holesMissing,
  });

  final String playerId;
  final int thru;
  // Null when this player has no number on the board being shown (no score yet, or no handicap on the net board).
  final int? total;
  final int? toPar;
  final int? rank;
  final bool tied;
  final int? playingHandicap;
  // True when the player never picked a tee and table, so the handicap rests on the round's default tee.
  final bool assumed;
  // Net board only: the player has scored but has no handicap, so there is no net score for them.
  final bool noHandicap;
  final bool withdrawn;
  final int pickups;
  // An organizer marked this card incomplete: listed with the score so far, but with no final position.
  final bool incomplete;
  final int holesMissing;

  bool get ranked => rank != null;
}

// Which board a round opens on: Net when anyone has a handicap and the round has not been set to gross only, else
// Gross. The switch on the screen can always change it.
LeaderboardView defaultView(Map? standings, Map? round) {
  final hasHandicaps = standings?['hasHandicaps'] == true;
  final handicapMode = (round?['scoring'] as Map?)?['handicapMode'];
  return hasHandicaps && handicapMode != 'gross' ? LeaderboardView.net : LeaderboardView.gross;
}

int? _int(Object? v) => v is num ? v.toInt() : null;

// The rows of one board, best rank first. Ranked players come first (ties in the server's order), then players who
// have scored but have no number on this board, then players who have not scored.
List<LeaderboardEntry> entriesFor(Map? standings, LeaderboardView view) {
  final rows = (standings?['rows'] as List?) ?? const [];
  final entries = <LeaderboardEntry>[];
  for (final raw in rows) {
    final row = raw as Map;
    final result = row[view == LeaderboardView.gross ? 'gross' : 'net'] as Map?;
    final thru = _int(row['thru']) ?? 0;
    entries.add(
      LeaderboardEntry(
        playerId: '${row['playerId']}',
        thru: thru,
        total: _int(result?['total']),
        toPar: _int(result?['toPar']),
        rank: _int(result?['rank']),
        tied: result?['tied'] == true,
        playingHandicap: _int(row['playingHandicap']),
        assumed: row['assumed'] == true,
        noHandicap: view == LeaderboardView.net && thru > 0 && result == null,
        withdrawn: row['withdrawn'] == true,
        pickups: _int(row['pickups']) ?? 0,
        incomplete: row['incomplete'] == true,
        holesMissing: _int(row['holesMissing']) ?? 0,
      ),
    );
  }
  int group(LeaderboardEntry e) => e.ranked ? 0 : (e.thru > 0 ? 1 : 2);
  // Dart's sort is not stable for lists, so keep the server's order as the final tiebreak.
  final order = {for (var i = 0; i < entries.length; i++) entries[i].playerId: i};
  entries.sort((a, b) {
    final byGroup = group(a).compareTo(group(b));
    if (byGroup != 0) return byGroup;
    if (a.ranked && b.ranked && a.rank != b.rank) return a.rank!.compareTo(b.rank!);
    return order[a.playerId]!.compareTo(order[b.playerId]!);
  });
  return entries;
}

// "1", "T3", or "-" for a player who is not ranked on this board.
String rankLabel(int? rank, bool tied, {bool incomplete = false}) => incomplete ? 'Inc' : (rank == null ? '-' : (tied ? 'T$rank' : '$rank'));

// Score to par as golfers write it: E, +2, -3.
String toParText(int? toPar) {
  if (toPar == null) return '-';
  if (toPar == 0) return 'E';
  return toPar > 0 ? '+$toPar' : '$toPar';
}

// "Final." for an ended round, or how many times the organizer has changed it since (every board document carries `amendments`).
String finalLine(Map? standings) {
  final amended = (standings?['amendments'] as num?)?.toInt() ?? 0;
  if (amended == 0) return 'Final.';
  return 'Final, amended $amended ${amended == 1 ? 'time' : 'times'} by the organizer.';
}

// What to say above the board: whether it is still provisional, and why there is nothing to rank yet.
String statusLine(Map? standings) {
  if (standings == null) return 'No scores yet.';
  if (standings['ready'] == false) return 'Add a course to this round (Round settings) so scores can be ranked against par.';
  if (standings['roundStatus'] == 'cancelled') return 'Cancelled: these scores do not count.';
  if (standings['ended'] == true || standings['provisional'] == false) return finalLine(standings);
  final outstanding = (standings['outstanding'] as num?)?.toInt() ?? 0;
  if (standings['provisional'] == true && outstanding > 0) {
    return 'Provisional: updates as scores come in. $outstanding ${outstanding == 1 ? 'card is' : 'cards are'} not finished yet.';
  }
  return 'Provisional: updates as scores come in.';
}

// ---- The tournament leaderboard: every round's result added up (tournaments/{id}/standings/strokePlay). ----
// Rows have the same shape as a round's (gross and net with total, toPar, rank, tied; thru, incomplete, ...), so
// entriesFor reads them too. On top of that each row carries a per-round breakdown, and the document lists the
// rounds that count in the order they were played.

class OverallRoundInfo {
  const OverallRoundInfo({required this.id, required this.label, required this.ended});

  final String id;
  // "R1", "R2": by position in the order played, or the round's own name when it has one.
  final String label;
  final bool ended;
}

List<OverallRoundInfo> overallRounds(Map? standings) {
  final rounds = (standings?['rounds'] as List?) ?? const [];
  return [
    for (var i = 0; i < rounds.length; i++)
      OverallRoundInfo(
        id: '${(rounds[i] as Map)['id']}',
        label: ((rounds[i] as Map)['name'] as String?)?.isNotEmpty == true ? '${(rounds[i] as Map)['name']}' : 'R${i + 1}',
        ended: (rounds[i] as Map)['ended'] == true,
      ),
  ];
}

// One player's score to par in one round on the board being shown; null when they have no number there.
int? roundToPar(Map? standings, String playerId, String roundId, LeaderboardView view) {
  final rows = (standings?['rows'] as List?) ?? const [];
  for (final raw in rows) {
    final row = raw as Map;
    if ('${row['playerId']}' != playerId) continue;
    final entry = ((row['rounds'] as Map?)?[roundId] as Map?)?[view == LeaderboardView.gross ? 'gross' : 'net'] as Map?;
    return _int(entry?['toPar']);
  }
  return null;
}

// What to say above the tournament board.
String overallStatusLine(Map? standings) {
  if (standings == null || standings['ready'] != true) return 'No scores yet.';
  final counted = (standings['roundsCounted'] as num?)?.toInt() ?? 0;
  final ended = (standings['roundsEnded'] as num?)?.toInt() ?? 0;
  final rounds = '$counted ${counted == 1 ? 'round' : 'rounds'}';
  if (standings['ended'] == true) {
    final amended = (standings['amendments'] as num?)?.toInt() ?? 0;
    return amended == 0 ? 'Final after $rounds.' : 'Final after $rounds, amended $amended ${amended == 1 ? 'time' : 'times'} by the organizer.';
  }
  return 'Provisional: $ended of $rounds ended, updates as scores come in.';
}
