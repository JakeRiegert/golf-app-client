import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/match_model.dart';

void main() {
  group('setup', () {
    test('reads what the round says, and is off for a round without match play', () {
      expect(matchEnabled({}), false);
      expect(matchEnabled({'match': {'enabled': false}}), false);
      final s = matchSetupOf({
        'match': {'enabled': true, 'scoring': 'gross', 'pointsMode': 'three', 'values': {'front': 1, 'back': 1, 'total': 2}},
      });
      expect(s.enabled, true);
      expect(s.net, false);
      expect(s.three, true);
      expect(s.total, 2);
    });

    test('says it in words', () {
      MatchSetup of(Map<String, Object?> m) => matchSetupOf({'match': {'enabled': true, ...m}});
      expect(setupLine(matchSetupOf({})), 'Match play is off.');
      expect(setupLine(of({})), 'Net · one point for the match');
      expect(setupLine(of({'scoring': 'gross', 'values': {'total': 2}})), 'Gross · one point for the match (worth 2)');
      expect(setupLine(of({'stakeCents': 500})), r'Net · one point for the match · $5 a point from each player');
      expect(setupLine(matchSetupOf({'match': {'enabled': false, 'stakeCents': 500}})), 'Match play is off.');
      expect(stakeText(250), r'$2.50');
      expect([parseStakeCents(''), parseStakeCents('5'), parseStakeCents(r'$2.50'), parseStakeCents('1000'), parseStakeCents('100000'), parseStakeCents('0.5')], [0, 500, 250, 100000, 10000000, 50]);
      expect([parseStakeCents('abc'), parseStakeCents('0'), parseStakeCents('100000.01'), parseStakeCents('1.234')], everyElement(isNull));
      expect(setupLine(of({'pointsMode': 'three'})), 'Net · front nine, back nine and whole round, 1 point each');
      expect(setupLine(of({'pointsMode': 'three', 'values': {'front': 1, 'back': 1, 'total': 2}})), 'Net · front nine 1, back nine 1, whole round 2');
    });

    test('writes points as people say them', () {
      expect([pointsText(1), pointsText(0.5), pointsText(1.5), pointsText(0), pointsText(3)], ['1', '½', '1½', '0', '3']);
    });
  });

  group('a match', () {
    test('is named by its sides, and its parts by what they cover', () {
      expect(matchTitle(['Alex'], ['Sam']), 'Alex v Sam');
      expect(matchTitle(['Alex', 'Dana'], ['Sam', 'Jo']), 'Alex & Dana v Sam & Jo');
      expect(partName('front'), 'Front nine');
      expect(partName('back'), 'Back nine');
      expect(partName('total'), 'Whole round');
      expect(partName('total', three: false), 'Match');
    });

    test('tells where a part stands', () {
      String line(Map<String, Object?> s) => segmentLine({'holes': List.filled(18, 0), ...s}, 'Alex', 'Sam');
      expect(line({'state': 'notStarted'}), 'Not started');
      expect(line({'state': 'inProgress', 'thru': 3, 'leader': null, 'lead': 0}), 'All square thru 3');
      expect(line({'state': 'inProgress', 'thru': 7, 'leader': 1, 'lead': 2}), 'Sam 2 UP thru 7');
      expect(line({'state': 'inProgress', 'thru': 15, 'leader': 0, 'lead': 3, 'dormie': true}), 'Alex 3 UP thru 15 (dormie)');
      expect(line({'state': 'won', 'leader': 0, 'margin': '3&2'}), 'Alex won 3&2');
      expect(line({'state': 'halved'}), 'Halved');
    });

    test('says what happened to an unfinished part, decided or not', () {
      Map<String, Object?> part([String? decision]) => {'state': 'unfinished', 'thru': 6, 'leader': 0, 'lead': 2, 'holes': List.filled(18, 0), 'decision': decision};
      expect(segmentLine(part(), 'Alex', 'Sam'), 'Unfinished after 6 of 18 holes: Alex 2 UP. Waiting for the organizer to decide.');
      expect(segmentLine(part('leader'), 'Alex', 'Sam'), 'Unfinished after 6 of 18 holes: Alex 2 UP. Point to the leader.');
      expect(segmentLine(part('drop'), 'Alex', 'Sam'), 'Unfinished after 6 of 18 holes: Alex 2 UP. Dropped.');
    });

    test('lists points only once a part is settled', () {
      expect(segmentPoints({'points': null}, 'Alex', 'Sam'), isNull);
      expect(segmentPoints({'points': [1, 0]}, 'Alex', 'Sam'), 'Alex 1, Sam 0');
      expect(segmentPoints({'points': [0.5, 0.5]}, 'Alex', 'Sam'), 'Alex ½, Sam ½');
    });

    test('lists the strokes given, and the conceded holes', () {
      String name(String id) => {'a': 'Alex', 'b': 'Sam'}[id]!;
      expect(strokesLine({'strokes': {'a': 0, 'b': 3}}, name), 'Sam gets 3 strokes');
      expect(strokesLine({'strokes': {'a': 0, 'b': 1}}, name), 'Sam gets 1 stroke');
      expect(strokesLine({'strokes': {'a': 0, 'b': 0}}, name), isNull);
      // A one-ball match: the strokes belong to the side, so its players read as one.
      String side(String id) => {'a': 'Alex', 'b': 'Sam', 'c': 'Jake', 'd': 'Dana'}[id]!;
      expect(
        strokesLine({'strokes': {'a': 0, 'b': 3, 'c': 3, 'd': 0}}, side, sides: [['a', 'd'], ['b', 'c']]),
        'Sam & Jake get 3 strokes',
      );
      expect(
        concededHoles({
          'holes': [
            {'hole': 1, 'conceded': null},
            {'hole': 2, 'conceded': 1},
            {'hole': 5, 'conceded': 0},
          ],
        }),
        [
          {'hole': 2, 'side': 1},
          {'hole': 5, 'side': 0},
        ],
      );
    });
  });

  group('the end of the round', () {
    final part = {
      'part': 'total',
      'matchId': 'm1',
      'key': 'm1_total',
      'thru': 3,
      'of': 18,
      'leader': 0,
      'lead': 2,
      'sides': [
        {'playerIds': ['a']},
        {'playerIds': ['b']},
      ],
    };
    String name(String id) => {'a': 'Alex', 'b': 'Sam'}[id]!;

    test('finds the unfinished parts in a refused End round, and nothing in any other error', () {
      expect(matchPendingFrom({'matchPending': [part]}), hasLength(1));
      expect(matchPendingFrom({'outstanding': []}), isEmpty);
      expect(matchPendingFrom(null), isEmpty);
      expect(matchPendingFrom('nope'), isEmpty);
    });

    test('describes each one', () {
      expect(pendingLine(part, name), 'Alex v Sam, whole round: after 3 of 18 holes, Alex 2 UP');
      expect(pendingLine({...part, 'thru': 0, 'leader': null, 'lead': 0}, name, three: false), 'Alex v Sam, match: not started');
    });

    test('labels the three choices', () {
      expect(decisionLabel('leader'), 'The point goes to the leader');
      expect(decisionLabel('halve'), 'Split the point');
      expect(decisionLabel('drop'), 'Drop it (nobody gets it)');
    });
  });
}
