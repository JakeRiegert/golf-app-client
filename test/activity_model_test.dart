import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/activity_model.dart';

// Every kind of event the server writes (functions/src/activity.ts ACTIVITY_TYPES) must read as a sentence. If a new type
// is added there and not here, the last test fails, so a player never sees a raw type name.

const types = [
  'tournament_started', 'tournament_reopened', 'tournament_updated', 'teams_created', 'team_updated', 'team_assigned',
  'handicap_changed', 'co_admin_changed', 'player_joined', 'player_removed', 'team_deleted', 'round_created', 'round_updated',
  'round_deleted', 'round_started', 'groups_changed', 'tee_time_changed', 'round_players_changed', 'round_ended',
  'round_cancelled', 'score_corrected', 'playing_handicap_changed', 'card_incomplete', 'card_marked_incomplete',
  'late_score_added', 'own_score_corrected', 'skins_settings_changed', 'skins_entry_set', 'skins_answer_voided',
  'skins_payment_received', 'skins_payment_undone', 'skins_money_visibility_changed', 'skins_plan_changed', 'group_skins_moved', 'group_skins_lineup_fixed', 'group_skins_answers_cleared',
  'match_settings_changed', 'hole_conceded', 'concession_undone', 'match_decision_set', 'team_competition_changed', 'round_team_points_changed', 'team_pot_changed', 'team_pot_tiebreak_set', 'cup_dormant', 'cup_decided',
];

String name(String id) => const {'jake': 'Jake', 'sam': 'Sam', 'alex': 'Alex'}[id] ?? id;

FeedEvent event(String type, {String? actor = 'jake', String? target, Map<String, dynamic> changes = const {}, Map<String, dynamic> data = const {}, DateTime? at}) =>
    FeedEvent.fromMap('e-$type', {'type': type, 'actorId': actor, 'targetPlayerId': target, 'changes': changes, 'data': data, 'at': at});

void main() {
  test('cup events read as sentences, crediting whoever sealed it', () {
    final sealed = [
      {'playerId': 'p1', 'hole': 10, 'margin': '10&8', 'winnerIds': ['p1'], 'loserIds': ['p2']},
    ];
    final standings = [
      {'teamId': 'A', 'name': 'Aces', 'points': 1},
      {'teamId': 'B', 'name': 'Birdies', 'points': 0},
    ];
    expect(
      describeEvent(event('cup_dormant', data: {'leaderName': 'Aces', 'standings': standings, 'sealed': sealed}), name),
      "Aces can't lose the cup now (a rival can only tie it). Aces 1, Birdies 0. p1 sealed it by winning hole 10 (10&8) against p2.",
    );
    expect(
      describeEvent(event('cup_decided', data: {'leaderName': 'Aces', 'standings': standings, 'sealed': sealed}), name),
      'Aces win the cup! Aces 1, Birdies 0. p1 sealed it by winning hole 10 (10&8) against p2.',
    );
    expect(
      describeEvent(event('cup_decided', data: {'leaderName': null, 'tiedNames': ['Aces', 'Birdies'], 'standings': standings, 'sealed': []}), name),
      'The cup finished level: Aces and Birdies. Aces 1, Birdies 0.',
    );
    expect(event('cup_decided', data: {'sealed': sealed}).people(), containsAll(['p1', 'p2']));
  });

  test('team pot events read as sentences', () {
    expect(describeEvent(event('team_pot_changed', data: {'to': {'places': [70, 30], 'tie': 'tiebreak'}}), name), 'Jake set the team pot to 70% / 30%, ties for first settled by a tiebreaker.');
    expect(describeEvent(event('team_pot_changed', data: {'to': {'places': [100], 'tie': 'split'}}), name), 'Jake set the team pot to winner takes all, ties split.');
    expect(describeEvent(event('team_pot_tiebreak_set', data: {'teamId': 'A', 'teamName': 'Aces', 'note': 'Longest putt made'}), name), 'Jake named Aces the winner of the team pot tiebreaker (Longest putt made).');
    expect(describeEvent(event('team_pot_tiebreak_set', data: {'teamId': null}), name), 'Jake took back the team pot tiebreaker result.');
  });

  test('team competition events read as sentences', () {
    expect(describeEvent(event('team_competition_changed', data: {'enabled': true}), name), 'Jake turned the team competition on.');
    expect(describeEvent(event('team_competition_changed', data: {'enabled': false}), name), 'Jake turned the team competition off.');
    expect(describeEvent(event('round_team_points_changed', data: {'number': 2, 'to': {'source': 'aggregate'}}), name), "Jake set the team points for Round 2 to come from each team's best scores.");
    expect(describeEvent(event('round_team_points_changed', data: {'number': 2, 'to': {'source': 'aggregate', 'aggregate': {'format': 'stableford'}}}), name), "Jake set the team points for Round 2 to come from each team's best Stableford totals.");
    expect(describeEvent(event('round_team_points_changed', data: {'number': 2, 'to': {'source': 'match'}}), name), 'Jake set the team points for Round 2 to come from the matches.');
  });

  test('match play events read as sentences', () {
    expect(describeEvent(event('hole_conceded', data: {'number': 2, 'hole': 7, 'playerIds': ['jake']}), name), 'Jake conceded hole 7 in Round 2. The hole goes to the other side.');
    // Recorded by the organizer for the other side, in the shape the server writes.
    expect(describeEvent(event('hole_conceded', data: {'number': 2, 'hole': 7, 'playerIds': ['sam', 'alex']}), name), 'Jake recorded that Sam & Alex conceded hole 7 in Round 2. The hole goes to the other side.');
    expect(describeEvent(event('hole_conceded', data: {'number': 2, 'hole': 7, 'playerIds': ['sam']}), name, me: 'sam'), 'Jake recorded that you conceded hole 7 in Round 2. The hole goes to the other side.');
    expect(describeEvent(event('concession_undone', data: {'number': 2, 'hole': 7}), name), 'Jake took back the concession of hole 7 in Round 2.');
    expect(describeEvent(event('match_decision_set', data: {'number': 2, 'from': 'drop', 'to': 'halve'}), name), 'Jake decided an unfinished match part in Round 2: point split.');
    expect(describeEvent(event('match_decision_set', data: {'number': 2, 'from': null, 'to': 'leader'}), name), 'Jake decided an unfinished match part in Round 2: point to the leader.');
    expect(describeEvent(event('match_settings_changed', data: {'number': 2, 'from': {'enabled': true}, 'to': {'enabled': false}}), name), 'Jake turned match play off for Round 2.');
    expect(describeEvent(event('match_settings_changed', data: {'number': 2, 'from': {'enabled': false}, 'to': {'enabled': true}}), name), 'Jake set match play for Round 2.');
  });

  test('every event type reads as a sentence, never a raw type name', () {
    for (final type in types) {
      final line = describeEvent(event(type, target: 'sam', data: {'number': 2}), name);
      expect(line, isNotEmpty, reason: type);
      expect(line, isNot(contains('_')), reason: type);
      expect(line, isNot('Something changed in the tournament.'), reason: type);
      expect(line.endsWith('.'), isTrue, reason: type);
    }
  });

  test('a skins payment reads as who paid whom, and who marked it', () {
    expect(describeEvent(event('skins_payment_received', actor: 'sam', target: 'alex', data: {'fromId': 'alex', 'toId': 'sam', 'cents': 2050}), name), r'Alex paid Sam $20.50, marked received by Sam.');
    // Seen by the person paid, with the organizer having marked it: "you" in the middle of a sentence, never "You".
    expect(describeEvent(event('skins_payment_received', actor: 'jake', target: 'alex', data: {'fromId': 'sam', 'toId': 'alex', 'cents': 250}), name, me: 'alex'), r'Sam paid you $2.50, marked received by Jake.');
    expect(describeEvent(event('skins_payment_received', actor: 'alex', target: 'sam', data: {'fromId': 'sam', 'toId': 'alex', 'cents': 250}), name, me: 'alex'), r'Sam paid you $2.50, marked received by you.');
    expect(describeEvent(event('skins_settings_changed', data: {'enabled': true, 'entry': 5.5, 'number': 1}), name), contains(r'$5.50 entry'));
    expect(
      describeEvent(event('skins_plan_changed', data: {'mode': 'same', 'entry': 10, 'rounds': 2, 'answersCleared': 3}), name),
      r'Jake set the same skins for every round: $10 entry. 2 rounds that have not started took it, and so will rounds added later. The terms changed, so answer in or out again.',
    );
    expect(describeEvent(event('skins_plan_changed', data: {'mode': 'same', 'entry': 5.5, 'rounds': 1, 'answersCleared': 0}), name), contains('1 round that has not started took it'));
    expect(describeEvent(event('skins_plan_changed', data: {'mode': 'each'}), name), 'Jake set skins for the event: set up round by round.');
    expect(describeEvent(event('skins_plan_changed', data: {'mode': 'none'}), name), 'Jake set skins for the event: no skins.');
    expect(describeEvent(event('skins_payment_undone', actor: 'sam', target: 'alex', data: {'fromId': 'alex', 'toId': 'sam', 'cents': 2000}), name), r'Sam took back the $20 payment from Alex to Sam. It is owed again.');
    expect(describeEvent(event('skins_money_visibility_changed', data: {'visible': true}), name), 'Jake turned the skins money board on for spectators.');
  });

  test('a score correction says who, which hole, old and new, and why', () {
    final line = describeEvent(
      event('score_corrected', target: 'sam', changes: {'hole4': {'from': 7, 'to': 5}}, data: {'number': 1, 'hole': 4, 'kind': 'played', 'reason': 'Misread the card'}),
      name,
    );
    expect(line, "Jake corrected Sam's score on hole 4 in Round 1 from 7 to 5. Reason: Misread the card.");
  });

  test('an organizer changing their own score is called out, with what it did to skins', () {
    final line = describeEvent(
      event('own_score_corrected', target: 'jake', changes: {'hole1': {'from': 4, 'to': 6}}, data: {
        'number': 1,
        'hole': 1,
        'reason': 'Counted wrong',
        'skins': {'holes': [{'hole': 1, 'from': 'jake', 'to': null}], 'money': {'jake': -1500, 'sam': 1500}},
      }),
      name,
    );
    expect(line, r'Jake changed their OWN score on hole 1 in Round 1 from 4 to 6. Reason: Counted wrong. Skins moved: hole 1 now has no skin, Jake -$15, Sam +$15.');
  });

  test('an organizer correcting a side they are on says it was the side\'s score', () {
    final line = describeEvent(
      event('own_score_corrected', target: 'jake', changes: {'hole1': {'from': 4, 'to': 6}}, data: {'number': 1, 'hole': 1, 'reason': 'Misread', 'sideId': 'side_a'}),
      name,
    );
    expect(line, startsWith("Jake changed their OWN side's score on hole 1 in Round 1 from 4 to 6."));
  });

  test('says when a correction moved a group skin, and when the organizer answered for a group game', () {
    final moved = describeEvent(
      event('score_corrected', target: 'sam', changes: {'hole2': {'from': 4, 'to': 6}}, data: {
        'number': 1,
        'hole': 2,
        'groupSkins': {'holes': [{'hole': 2, 'from': 'sam', 'to': 'alex'}], 'money': {'sam': -500, 'alex': 500}},
      }),
      name,
    );
    expect(moved, endsWith(r' Group skins moved: hole 2 now goes to Alex, Alex +$5, Sam -$5.'));
    expect(describeEvent(event('skins_entry_set', target: 'sam', data: {'number': 1, 'in': false, 'groupId': 'g1'}), name), "Jake put Sam out of their group's skins for Round 1.");
    expect(describeEvent(event('skins_entry_set', target: 'sam', data: {'number': 1, 'in': true}), name), 'Jake put Sam in skins for Round 1.');
    expect(describeEvent(event('skins_entry_set', target: 'sam', data: {'number': 1, 'in': false, 'groupId': 'g1'}), name, me: 'sam'), "Jake put you out of your group's skins for Round 1.");
    // Told that a change in the terms cleared your answer.
    expect(describeEvent(event('group_skins_answers_cleared', target: 'sam', data: {'number': 1, 'entry': 6, 'off': false}), name, me: 'sam'), "Jake changed your group's skins for Round 1 to a \$6 entry, so answer in or out again.");
    expect(describeEvent(event('group_skins_answers_cleared', target: 'sam', data: {'number': 1, 'off': true}), name, me: 'sam'), "Jake turned off your group's skins for Round 1, so your answer is gone.");
    // The organizer fixing who is in after the group teed off: each player in the game gets the same sentence.
    final fixedLineup = event('group_skins_lineup_fixed', target: 'alex', data: {'number': 1, 'playerId': 'sam', 'in': true, 'groupId': 'g1'});
    expect(describeEvent(fixedLineup, name), "Jake put Sam in their group's skins for Round 1. The game is worked out again from hole 1.");
    expect(describeEvent(fixedLineup, name, me: 'alex'), "Jake put Sam in your group's skins for Round 1. The game is worked out again from hole 1.");
    expect(describeEvent(event('group_skins_lineup_fixed', target: 'sam', data: {'number': 1, 'playerId': 'sam', 'in': false}), name, me: 'sam'), "Jake put you out of your group's skins for Round 1. The game is worked out again from hole 1.");
    // The note a group's players get when a correction moved their group's skin: same order for everyone.
    final note = event('group_skins_moved', target: 'sam', data: {
      'number': 1,
      'hole': 2,
      'correctedPlayerId': 'alex',
      'groupSkins': {'holes': [{'hole': 2, 'from': 'sam', 'to': 'alex'}], 'money': {'sam': -500, 'alex': 500}},
    });
    expect(describeEvent(note, name), r"Jake corrected Alex's score on hole 2 in Round 1. Group skins moved: hole 2 now goes to Alex, Alex +$5, Sam -$5.");
    expect(describeEvent(note, name, me: 'sam'), r"Jake corrected Alex's score on hole 2 in Round 1. Group skins moved: hole 2 now goes to Alex, Alex +$5, you -$5.");
  });

  test('says You for the signed-in player', () {
    final line = describeEvent(event('score_corrected', target: 'sam', changes: {'hole1': {'from': 4, 'to': 3}}, data: {'number': 1, 'hole': 1}), name, me: 'sam');
    expect(line, startsWith('Jake corrected your score'));
    expect(describeEvent(event('player_joined', actor: 'sam', target: 'sam'), name, me: 'sam'), 'You joined the tournament.');
  });

  test('handicap lines show the value and the previous one', () {
    expect(describeEvent(event('handicap_changed', target: 'alex', changes: {'handicap': {'from': null, 'to': 9.4}}), name), "Jake set Alex's handicap to 9.4.");
    expect(describeEvent(event('playing_handicap_changed', target: 'sam', changes: {'handicap': {'from': 18, 'to': 12}}, data: {'number': 1, 'reason': 'Wrong index'}), name),
        "Jake set Sam's handicap for Round 1 to 12 (was 18). Reason: Wrong index.");
    expect(describeEvent(event('playing_handicap_changed', target: 'sam', changes: {'handicap': {'from': 12, 'to': null}}, data: {'number': 1}), name),
        "Jake removed Sam's handicap override for Round 1.");
  });

  test('round lines name the round, the date and the course', () {
    expect(describeEvent(event('round_created', data: {'number': 2, 'name': 'Day 2', 'date': '2026-11-14', 'courseName': 'Four Bridges'}), name),
        'Jake added Round 2 (Day 2) on 2026-11-14 at Four Bridges.');
    expect(describeEvent(event('round_ended', data: {'number': 1, 'incompleteCards': 3}), name), contains('3 cards are incomplete'));
    expect(describeEvent(event('round_cancelled', data: {'number': 3, 'reason': 'Weather'}), name), contains('Reason: Weather.'));
  });

  test('incomplete marks list the players', () {
    final line = describeEvent(event('card_marked_incomplete', data: {'number': 1, 'marked': ['sam', 'alex'], 'cleared': [], 'reason': null}), name);
    expect(line, 'Jake marked Sam and Alex incomplete in Round 1.');
    expect(event('card_marked_incomplete', data: {'marked': ['sam', 'alex']}).people(), {'jake', 'sam', 'alex'});
  });

  test('a correction names everyone whose skins or money it moved, so no name reads as Someone', () {
    final e = event('score_corrected', target: 'jake', data: {
      'skins': {
        'holes': [{'hole': 3, 'from': 'sam', 'to': 'alex'}],
        'money': {'alex': 88, 'kim': 136, 'jake': -268},
      },
      'groupSkins': {'holes': [], 'money': {'lee': 44}},
    });
    expect(e.people(), {'jake', 'alex', 'kim', 'lee'});
    expect(event('skins_payment_received', data: {'fromId': 'lee', 'toId': 'sam', 'cents': 600}).people(), {'jake', 'lee', 'sam'});
    expect(event('group_skins_moved', data: {'correctedPlayerId': 'kim'}).people(), {'jake', 'kim'});
  });

  test('team and co-admin lines', () {
    expect(describeEvent(event('teams_created', data: {'count': 2, 'names': ['Red', 'Blue']}), name), 'Jake created 2 teams: Red and Blue.');
    expect(describeEvent(event('team_assigned', target: 'sam', changes: {'teamId': {'from': null, 'to': 't1'}}, data: {'teamName': 'Red'}), name), 'Jake put Sam on Red.');
    expect(describeEvent(event('co_admin_changed', target: 'sam', changes: {'coAdminId': {'from': null, 'to': 'sam'}}), name), 'Jake made Sam the co-admin.');
    expect(describeEvent(event('co_admin_changed', target: 'sam', changes: {'coAdminId': {'from': 'sam', 'to': null}}), name), 'Jake removed Sam as co-admin.');
  });

  test('merging keeps one copy of each event, newest first', () {
    final a = FeedEvent.fromMap('a', {'type': 'x', 'at': DateTime(2026, 12, 1)});
    final b = FeedEvent.fromMap('b', {'type': 'x', 'at': DateTime(2026, 12, 3)});
    final c = FeedEvent.fromMap('c', {'type': 'x', 'at': null});
    expect(mergeEvents([[a, b], [b, c]]).map((e) => e.id), ['c', 'b', 'a']);
  });

  test('group skins notes written for each moved player show once to someone who can read both', () {
    final at = DateTime(2026, 12, 25, 19, 23);
    FeedEvent note(String id, String target) => FeedEvent.fromMap(id, {
          'type': 'group_skins_moved',
          'actorId': 'jake',
          'targetPlayerId': target,
          'at': at,
          'data': {'roundId': 'r1', 'hole': 2, 'correctedPlayerId': 'dana'},
        });
    final other = FeedEvent.fromMap('o', {'type': 'group_skins_moved', 'actorId': 'jake', 'targetPlayerId': 'dana', 'at': DateTime(2026, 12, 25, 20), 'data': {'roundId': 'r1', 'hole': 3, 'correctedPlayerId': 'dana'}});
    final plain = FeedEvent.fromMap('p', {'type': 'score_corrected', 'at': at});
    final events = [note('a', 'dana'), note('b', 'jake'), other, plain];
    // An organizer who is also in the group keeps the note addressed to them.
    expect(dedupeGroupSkinsNotes(events, me: 'jake').map((e) => e.id), ['b', 'o', 'p']);
    // An organizer outside the group still reads it once.
    expect(dedupeGroupSkinsNotes(events, me: 'owner').map((e) => e.id), ['a', 'o', 'p']);
    // A player who only sees their own note is untouched.
    expect(dedupeGroupSkinsNotes([note('a', 'dana'), plain], me: 'dana').map((e) => e.id), ['a', 'p']);
  });

  test('new terms and Fix who is in write one note per player, and an organizer reads each change once', () {
    final at = DateTime(2026, 12, 31, 9, 30);
    FeedEvent cleared(String id, String target, {num entry = 3, DateTime? when}) => FeedEvent.fromMap(id, {
          'type': 'group_skins_answers_cleared',
          'actorId': 'jake',
          'targetPlayerId': target,
          'at': when ?? at,
          'data': {'roundId': 'r1', 'number': 1, 'groupId': 'g2', 'entry': entry, 'off': false},
        });
    // Four players in the other group were each told; the organizer (not one of them) can read all four.
    final four = [cleared('a', 'pat'), cleared('b', 'kim'), cleared('c', 'lee'), cleared('d', 'max')];
    expect(dedupeGroupSkinsNotes(four, me: 'jake').map((e) => e.id), ['a']);
    // A player reads only their own.
    expect(dedupeGroupSkinsNotes([four[1]], me: 'kim').map((e) => e.id), ['b']);
    // A later change to the terms is a different note.
    final later = cleared('e', 'pat', entry: 4, when: DateTime(2026, 12, 31, 9, 40));
    expect(dedupeGroupSkinsNotes([...four, later], me: 'jake').map((e) => e.id), ['a', 'e']);
    // The organizer reads it as being about somebody else's group, never as "your group".
    expect(describeEvent(four.first, name, me: 'jake'), "You changed a group's skins for Round 1 to a \$3 entry, so its players answer in or out again.");
    expect(describeEvent(four.first, name, me: 'pat'), "Jake changed your group's skins for Round 1 to a \$3 entry, so answer in or out again.");
    final off = FeedEvent.fromMap('o', {'type': 'group_skins_answers_cleared', 'actorId': 'jake', 'targetPlayerId': 'pat', 'at': at, 'data': {'roundId': 'r1', 'number': 1, 'groupId': 'g2', 'off': true}});
    expect(describeEvent(off, name, me: 'jake'), "You turned off a group's skins for Round 1, so its players' answers are gone.");

    // Fix who's in: everyone who was in the game is told the same sentence; the organizer in that group keeps their own.
    FeedEvent fixed(String id, String target) => FeedEvent.fromMap(id, {
          'type': 'group_skins_lineup_fixed',
          'actorId': 'jake',
          'targetPlayerId': target,
          'at': at,
          'data': {'roundId': 'r1', 'number': 1, 'groupId': 'g1', 'playerId': 'sam', 'in': false},
        });
    final fixes = [fixed('x', 'alex'), fixed('y', 'jake'), fixed('z', 'sam')];
    expect(dedupeGroupSkinsNotes(fixes, me: 'jake').map((e) => e.id), ['y']);
    expect(dedupeGroupSkinsNotes(fixes, me: 'owner').map((e) => e.id), ['x']);
    // Putting the same player back in is a separate change.
    final back = FeedEvent.fromMap('w', {
      'type': 'group_skins_lineup_fixed',
      'actorId': 'jake',
      'targetPlayerId': 'jake',
      'at': DateTime(2026, 12, 31, 9, 45),
      'data': {'roundId': 'r1', 'number': 1, 'groupId': 'g1', 'playerId': 'sam', 'in': true},
    });
    expect(dedupeGroupSkinsNotes([...fixes, back], me: 'jake').map((e) => e.id), ['y', 'w']);
  });

  test('times read as today, yesterday or a date', () {
    final now = DateTime(2026, 12, 12, 17, 0);
    expect(whenText(DateTime(2026, 12, 12, 16, 31), now), 'Today 4:31 pm');
    expect(whenText(DateTime(2026, 12, 11, 9, 5), now), 'Yesterday 9:05 am');
    expect(whenText(DateTime(2026, 11, 3, 0, 7), now), 'Nov 3, 12:07 am');
    expect(whenText(null, now), 'just now');
  });
}
