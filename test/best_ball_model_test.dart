import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/best_ball_model.dart';

void main() {
  test('reads the best ball setting and describes it', () {
    final round = {
      'formats': [
        {'formatId': 'strokePlay'},
        {'formatId': 'bestBall', 'config': {'count': 2, 'allowancePercent': 90}},
      ],
    };
    expect(bestBallOn(round), true);
    final s = bestBallSetupOf(round)!;
    expect([s.count, s.allowancePercent], [2, 90]);
    expect(bestBallLine(s), "Each side adds up its best 2 balls on every hole · net uses 90% of each player's handicap.");
    expect(bestBallLine(const BestBallSetup(count: 1, allowancePercent: 85)), startsWith('Each side adds up its best ball on every hole'));
    expect(bestBallOn({'formats': [{'formatId': 'strokePlay'}]}), false);
  });

  test('formatsWith keeps the other formats when one changes', () {
    final round = {
      'formats': [
        {'formatId': 'strokePlay'},
        {'formatId': 'stableford', 'config': {'preset': 'club'}},
        {'formatId': 'bestBall', 'config': {'count': 1}},
      ],
    };
    final off = formatsWith(round, 'bestBall', null);
    expect(off.map((f) => f['formatId']), ['strokePlay', 'stableford']);
    final on = formatsWith({'formats': [{'formatId': 'strokePlay'}]}, 'bestBall', {'count': 2});
    expect(on.map((f) => f['formatId']), ['strokePlay', 'bestBall']);
    expect((on.last['config'] as Map)['count'], 2);
    final changed = formatsWith(round, 'stableford', {'preset': 'standard'});
    expect(changed.map((f) => f['formatId']), ['strokePlay', 'bestBall', 'stableford']);
  });

  test('orders the board by place for the chosen view and words the scores', () {
    final entries = bestBallEntries({
      'rows': [
        {'sideId': 'a', 'groupId': 'g', 'playerIds': ['p1', 'p2'], 'thru': 9, 'gross': {'total': 36, 'toPar': 0, 'rank': 2, 'tied': false}, 'net': {'total': 30, 'toPar': -6, 'rank': 1, 'tied': false}},
        {'sideId': 'b', 'groupId': 'g', 'playerIds': ['p3', 'p4'], 'thru': 0, 'gross': null, 'net': null},
        {'sideId': 'c', 'groupId': 'g', 'playerIds': ['p5', 'p6'], 'thru': 9, 'gross': {'total': 35, 'toPar': -1, 'rank': 1, 'tied': true}, 'net': {'total': 31, 'toPar': -5, 'rank': 2, 'tied': false}},
      ],
    });
    expect(bestBallOrdered(entries, net: false).map((e) => e.sideId), ['c', 'a', 'b']);
    expect(bestBallOrdered(entries, net: true).map((e) => e.sideId), ['a', 'c', 'b']);
    expect(bestBallPos(entries[2], net: false), 'T1');
    expect(bestBallPos(entries[1], net: false), '-');
    expect(bestBallScore(entries[0], net: true), '-6');
    expect(bestBallScore(entries[0], net: false), 'E');
  });

  test('the no handicap warning names who plays as scratch', () {
    String name(String id) => {'a': 'Alex', 'b': 'Sam'}[id]!;
    expect(noHandicapWarning(const [], name), '');
    expect(noHandicapWarning(['a'], name), 'Alex has no handicap set and will play as scratch (0) in this handicapped event.');
    expect(noHandicapWarning(['a', 'b'], name), 'Alex, Sam have no handicap set and will play as scratch (0) in this handicapped event.');
    expect(noHandicapWarning(['a'], name, me: 'a'), startsWith('You have no handicap set'));
    expect(noHandicapWarning(['a', 'b'], name, me: 'a'), 'You and Sam have no handicap set and will play as scratch (0). Add yours before the round starts.');
    expect(noHandicapIds([('a', null), ('b', 12.4), ('c', 0)]), ['a']);
  });

  test('says how ties are broken', () {
    expect(tiebreakLine('hardestHoles'), startsWith('Ties: the better score on the hardest holes'));
    expect(tiebreakLine('countback'), 'Ties: countback on the last holes.');
    expect(tiebreakLine(null), 'Ties stay tied.');
  });
}
