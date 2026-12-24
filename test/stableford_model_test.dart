import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/stableford_model.dart';
import 'package:golf_app_client/scoring_helpers.dart';

void main() {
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
    expect(stablefordStatus({'ended': false}), startsWith('Provisional'));
  });

  test('a net double bogey round leaves the cap to the server', () {
    expect(maxScoreFor('netDoubleBogey', null, 4), maxStrokes);
    expect(maxScoreFor('doublePar', null, 4), 8);
  });
}
