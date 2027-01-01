import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/setup/setup_checklist.dart';

const ok = PlayerFacts(hasHandicap: true, hasTeam: true);
const noHcp = PlayerFacts(hasHandicap: false, hasTeam: true);
const noTeam = PlayerFacts(hasHandicap: true, hasTeam: false);
const full = RoundFacts(hasCourse: true, groupCount: 2);

CheckItem item(List<CheckItem> l, String id) => l.firstWhere((i) => i.id == id);

void main() {
  test('a brand new tournament: only the organizer, no rounds', () {
    final l = checklistItems(teamsOn: false, players: [ok], rounds: []);
    expect(item(l, 'invite').state, CheckState.todo);
    expect(item(l, 'handicaps').state, CheckState.done);
    expect(item(l, 'teams').state, CheckState.off);
    expect(item(l, 'rounds').state, CheckState.todo);
    expect(item(l, 'groups').state, CheckState.off);
    expect(canStartTournament([]), isFalse);
  });

  test('handicaps: some missing warns, all missing is still to do', () {
    var l = checklistItems(teamsOn: false, players: [ok, noHcp, noHcp], rounds: [full]);
    expect(item(l, 'handicaps').state, CheckState.warn);
    expect(item(l, 'handicaps').detail, '2 players without one play as scratch');
    l = checklistItems(teamsOn: false, players: [noHcp, noHcp], rounds: [full]);
    expect(item(l, 'handicaps').state, CheckState.todo);
    l = checklistItems(teamsOn: false, players: [noHcp, ok], rounds: [full]);
    expect(item(l, 'handicaps').detail, '1 player without one plays as scratch');
  });

  test('teams only count when the team switch is on', () {
    expect(item(checklistItems(teamsOn: false, players: [noTeam], rounds: []), 'teams').state, CheckState.off);
    final l = checklistItems(teamsOn: true, players: [ok, noTeam], rounds: []);
    expect(item(l, 'teams').state, CheckState.warn);
    expect(item(l, 'teams').detail, '1 player not on a team');
  });

  test('rounds and groups', () {
    final l = checklistItems(
      teamsOn: false,
      players: [ok, ok],
      rounds: [full, const RoundFacts(hasCourse: false, groupCount: 0)],
    );
    expect(item(l, 'invite').state, CheckState.done);
    expect(item(l, 'invite').detail, '2 players in');
    expect(item(l, 'rounds').state, CheckState.warn);
    expect(item(l, 'rounds').detail, '2 rounds · 1 course missing');
    expect(item(l, 'groups').state, CheckState.warn);
    expect(item(l, 'groups').detail, '1 round without groups');
    expect(canStartTournament([full]), isTrue);
  });

  test('everything finished', () {
    final l = checklistItems(teamsOn: true, players: [ok, ok, ok], rounds: [full, full, full]);
    expect(l.where((i) => i.state != CheckState.done), isEmpty);
    expect(item(l, 'rounds').detail, '3 rounds');
  });
}
