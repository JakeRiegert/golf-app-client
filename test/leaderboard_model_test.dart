import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/leaderboard_model.dart';

Map<String, Object?> row(String id, {int thru = 0, Map? gross, Map? net, int? hcp, bool assumed = false, int pickups = 0}) => {
  'playerId': id,
  'thru': thru,
  'gross': gross,
  'net': net,
  'playingHandicap': hcp,
  'assumed': assumed,
  'pickups': pickups,
  'withdrawn': false,
};

Map<String, Object?> result(int total, int toPar, int rank, {bool tied = false}) => {'total': total, 'toPar': toPar, 'rank': rank, 'tied': tied};

void main() {
  final standings = {
    'ready': true,
    'provisional': true,
    'hasHandicaps': true,
    'rows': [
      row('a', thru: 3, gross: result(15, 3, 2), net: result(11, -1, 1), hcp: 19),
      row('b', thru: 3, gross: result(12, 0, 1), net: result(12, 0, 2), hcp: 0),
      row('c', thru: 2, gross: result(8, 0, 1, tied: true)), // no handicap: gross only
      row('d'), // has not played
    ],
  };

  test('opens on Net when anyone has a handicap and the round is not gross only', () {
    expect(defaultView(standings, {'scoring': {'handicapMode': 'net'}}), LeaderboardView.net);
    expect(defaultView(standings, {'scoring': {'handicapMode': 'gross'}}), LeaderboardView.gross);
    expect(defaultView({'hasHandicaps': false}, {'scoring': {'handicapMode': 'net'}}), LeaderboardView.gross);
    expect(defaultView(null, null), LeaderboardView.gross);
  });

  test('the gross board lists ranked players first, then those who have not played', () {
    final entries = entriesFor(standings, LeaderboardView.gross);
    expect(entries.map((e) => e.playerId), ['b', 'c', 'a', 'd']); // ranks 1, 1 (c tied, in the server's order), 2, none
    expect(entries.first.rank, 1);
    expect(entries.last.ranked, isFalse);
    expect(entries.last.thru, 0);
  });

  test('the net board puts a player with no handicap after the ranked ones, marked as having none', () {
    final entries = entriesFor(standings, LeaderboardView.net);
    expect(entries.map((e) => e.playerId), ['a', 'b', 'c', 'd']);
    expect(entries[2].noHandicap, isTrue);
    expect(entries[3].noHandicap, isFalse); // d has not played: nothing to explain
    expect(entries[0].toPar, -1);
    expect(entries[0].playingHandicap, 19);
  });

  test('labels', () {
    expect(rankLabel(1, false), '1');
    expect(rankLabel(3, true), 'T3');
    expect(rankLabel(null, false), '-');
    expect(rankLabel(null, false, incomplete: true), 'Inc');
    expect(toParText(0), 'E');
    expect(toParText(2), '+2');
    expect(toParText(-3), '-3');
    expect(toParText(null), '-');
  });

  test('status line says provisional, final, or what is missing', () {
    expect(statusLine(null), 'No scores yet.');
    expect(statusLine({'ready': true, 'provisional': true}), startsWith('Provisional'));
    expect(statusLine({'ready': true, 'provisional': false}), 'Final.');
    expect(statusLine({'ready': true, 'provisional': false, 'ended': true, 'amendments': 0}), 'Final.');
    expect(statusLine({'ready': true, 'provisional': false, 'ended': true, 'amendments': 2}), 'Final, amended 2 times by the organizer.');
    expect(statusLine({'ready': true, 'provisional': false, 'ended': true, 'amendments': 1}), contains('1 time by'));
    expect(statusLine({'ready': true, 'roundStatus': 'cancelled'}), startsWith('Cancelled'));
    expect(statusLine({'ready': true, 'provisional': true, 'outstanding': 2}), contains('2 cards are not finished'));
    expect(statusLine({'ready': false}), contains('Add a course'));
  });

  test('an empty or missing document gives no rows', () {
    expect(entriesFor(null, LeaderboardView.gross), isEmpty);
    expect(entriesFor({'rows': []}, LeaderboardView.net), isEmpty);
  });
}
