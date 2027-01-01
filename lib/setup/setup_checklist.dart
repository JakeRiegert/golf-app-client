// The "what is left to set up" list on a tournament that has not started. Plain Dart so it is unit tested; the screen in
// trip_hub.dart only draws what this returns.

enum CheckState {
  /// Finished.
  done,
  /// Not done yet.
  todo,
  /// Done but something is off (a missing handicap, a round with no groups).
  warn,
  /// Optional and not in use (teams switched off).
  off,
}

enum CheckTarget { invite, people, rounds }

class CheckItem {
  const CheckItem(this.id, this.state, this.title, this.detail, this.target);

  final String id;
  final CheckState state;
  final String title;
  final String detail;
  final CheckTarget target;
}

/// What the checklist needs to know about one round.
class RoundFacts {
  const RoundFacts({required this.hasCourse, required this.groupCount});

  final bool hasCourse;
  final int groupCount;
}

/// What it needs to know about one player on the roster (withdrawn players are left out by the caller).
class PlayerFacts {
  const PlayerFacts({required this.hasHandicap, required this.hasTeam});

  final bool hasHandicap;
  final bool hasTeam;
}

String _plural(int n, String one, [String? many]) => '$n ${n == 1 ? one : (many ?? '${one}s')}';

List<CheckItem> checklistItems({required bool teamsOn, required List<PlayerFacts> players, required List<RoundFacts> rounds}) {
  final noHandicap = players.where((p) => !p.hasHandicap).length;
  final noTeam = players.where((p) => !p.hasTeam).length;
  final noCourse = rounds.where((r) => !r.hasCourse).length;
  final noGroups = rounds.where((r) => r.groupCount == 0).length;
  return [
    CheckItem(
      'invite',
      players.length > 1 ? CheckState.done : CheckState.todo,
      'Invite people',
      players.length > 1 ? '${_plural(players.length, 'player')} in' : 'Share the code so people can join',
      CheckTarget.invite,
    ),
    CheckItem(
      'handicaps',
      players.isEmpty || noHandicap == 0
          ? CheckState.done
          : (noHandicap == players.length ? CheckState.todo : CheckState.warn),
      'Handicaps',
      noHandicap == 0
          ? 'Everyone has one'
          : (noHandicap == players.length ? 'Nobody has one yet. Everyone plays as scratch.' : '${_plural(noHandicap, 'player')} without one ${noHandicap == 1 ? 'plays' : 'play'} as scratch'),
      CheckTarget.people,
    ),
    CheckItem(
      'teams',
      !teamsOn ? CheckState.off : (noTeam == 0 ? CheckState.done : CheckState.warn),
      'Teams',
      !teamsOn ? 'Off. Optional.' : (noTeam == 0 ? 'Everyone is on a team' : '${_plural(noTeam, 'player')} not on a team'),
      CheckTarget.people,
    ),
    CheckItem(
      'rounds',
      rounds.isEmpty ? CheckState.todo : (noCourse == 0 ? CheckState.done : CheckState.warn),
      'Rounds',
      rounds.isEmpty ? 'Add your first round' : (noCourse == 0 ? _plural(rounds.length, 'round') : '${_plural(rounds.length, 'round')} · ${_plural(noCourse, 'course')} missing'),
      CheckTarget.rounds,
    ),
    CheckItem(
      'groups',
      rounds.isEmpty ? CheckState.off : (noGroups == 0 ? CheckState.done : CheckState.warn),
      'Groups',
      rounds.isEmpty ? 'After the rounds' : (noGroups == 0 ? 'Every round has groups' : '${_plural(noGroups, 'round')} without groups'),
      CheckTarget.rounds,
    ),
  ];
}

/// A tournament can start once it has a round.
bool canStartTournament(List<RoundFacts> rounds) => rounds.isNotEmpty;
