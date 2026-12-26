import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/recap_model.dart';
import 'package:golf_app_client/stableford_model.dart';
import 'package:golf_app_client/scoring_helpers.dart';

void main() {
  recapTests();
  Map<String, dynamic> roundWith(Map config) => {
    'formats': [
      {'formatId': 'strokePlay', 'config': {}},
      {'formatId': 'stableford', 'config': config},
    ],
  };

  test('a round only has Stableford when its formats say so', () {
    expect(stablefordOn({'formats': [{'formatId': 'strokePlay'}]}), false);
    expect(stablefordOn(null), false);
    expect(stablefordSetupOf({'formats': []}), isNull);
    expect(stablefordOn(roundWith({})), true);
  });

  test('says the club format in words', () {
    final s = stablefordSetupOf(roundWith({
      'points': {'worse': 0, 'bogey': 2, 'par': 3, 'birdie': 5, 'eagle': 8, 'albatross': 11},
      'scoring': 'gross',
      'addHandicap': true,
      'highHandicap': {'min': 19, 'doubleBogeyPoints': 1},
    }))!;
    expect(
      stablefordLine(s),
      'Gross, no stroke holes · handicap added to the points · double bogey or worse 0, bogey 2, par 3, birdie 5, eagle 8, double eagle 11 · handicap 19+: a holed-out double bogey is 1',
    );
  });

  test('says a net table with no extras', () {
    final s = stablefordSetupOf(roundWith({'points': {'worse': 0, 'bogey': 1, 'par': 2, 'birdie': 3, 'eagle': 4, 'albatross': 5}, 'scoring': 'net', 'addHandicap': false, 'highHandicap': null}))!;
    expect(stablefordLine(s), 'Net (handicap strokes count) · double bogey or worse 0, bogey 1, par 2, birdie 3, eagle 4, double eagle 5');
  });

  test('reads the rows and says the place', () {
    final entries = stablefordEntries({
      'rows': [
        {'playerId': 'a', 'thru': 18, 'points': 30, 'handicap': 10, 'total': 40, 'rank': 1, 'tied': true},
        {'playerId': 'b', 'thru': 18, 'points': 30, 'handicap': 10, 'total': 40, 'rank': 1, 'tied': true},
        {'playerId': 'c', 'thru': 4, 'points': 6, 'handicap': 0, 'total': null, 'rank': null, 'needsHandicap': true},
        {'playerId': 'd', 'thru': 9, 'points': 9, 'handicap': 5, 'total': 14, 'rank': null, 'incomplete': true},
      ],
    });
    expect(entries.map(stablefordPos), ['T1', 'T1', '-', 'Inc']);
    expect(entries[2].needsHandicap, true);
    expect(entries[0].total, 40);
  });

  test('the status line', () {
    expect(stablefordStatus(null), 'No scores yet.');
    expect(stablefordStatus({'ended': true}), 'Final.');
    expect(stablefordStatus({'ended': true, 'amendments': 1}), 'Final, amended 1 time by the organizer.');
    expect(stablefordStatus({'ended': false}), startsWith('Provisional'));
  });

  test('a net double bogey round leaves the cap to the server', () {
    expect(maxScoreFor('netDoubleBogey', null, 4), maxStrokes);
    expect(maxScoreFor('doublePar', null, 4), 8);
  });
}

void recapTests() {
  String name(String id) => {'a': 'Jake', 'b': 'Sam', 'c': 'Alex'}[id] ?? id;
  final doc = {
    'winners': ['a'],
    'margin': 3,
    'standings': [
      {'playerId': 'a', 'rank': 1, 'tied': false, 'total': 44, 'points': 31, 'handicap': 13, 'birdies': 2, 'pars': 9, 'bogeys': 5, 'doubles': 2},
      {'playerId': 'b', 'rank': 2, 'tied': false, 'total': 41, 'points': 41, 'handicap': 0},
      {'playerId': 'c', 'rank': null, 'tied': false, 'total': null, 'points': 12, 'handicap': 0, 'needsHandicap': true},
    ],
    'bestNine': {'nine': 'back', 'points': 22, 'playerIds': ['b']},
    'mostBirdies': {'count': 2, 'playerIds': ['a']},
    'easiestHole': {'hole': 5, 'avgPoints': 3.25},
    'hardestHole': {'hole': 12, 'avgPoints': 1.5},
  };

  test('stableford recap: the summary, the board lines and your own line', () {
    expect(stablefordSummaryLines(doc, name), [
      'Jake won with 44, 3 points ahead.',
      'Best back nine: Sam, 22 points.',
      'Most birdies or better: Jake, 2.',
      'The field scored most on hole 5 (3.25 points on average) and least on hole 12 (1.5).',
    ]);
    expect(stablefordBoardLine((doc['standings'] as List)[0] as Map, name), '1. Jake 44 (31 + 13 handicap)');
    expect(stablefordBoardLine((doc['standings'] as List)[1] as Map, name), '2. Sam 41 (41 points)');
    expect(stablefordBoardLine((doc['standings'] as List)[2] as Map, name), 'Alex: 12 points so far, no total (no handicap)');
    expect(stablefordYouLine(doc, 'a'), '1st, 44 (31 points + 13 handicap). 2 birdies or better, 9 pars, 5 bogeys, 2 double bogeys or worse.');
    expect(stablefordYouLine(doc, 'zz'), '');
    expect(stablefordYouHoles({'players': {'a': {'2': 0, '1': 3, '10': 5}}}, 'a'), 'Points by hole: 1: 3, 2: 0, 10: 5');
    expect(stablefordYouHoles(null, 'a'), '');
  });

  test('a tie for the win says so', () {
    final tie = {
      'winners': ['a', 'b'],
      'margin': null,
      'standings': [
        {'playerId': 'a', 'rank': 1, 'tied': true, 'total': 40, 'points': 40, 'handicap': 0},
      ],
    };
    expect(stablefordSummaryLines(tie, name), ['Jake and Sam tied for the win with 40.']);
  });
}
