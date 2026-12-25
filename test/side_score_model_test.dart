import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/activity_model.dart';
import 'package:golf_app_client/side_score_model.dart';

Map<String, dynamic> round(List<Map<String, Object?>> formats) => {'formats': formats};

String name(String id) => {'a': 'Jake', 'b': 'Sam', 'c': 'Mike'}[id] ?? id;

void main() {
  group('the round setting', () {
    test('reads a scramble, an alternate shot and a double alternate shot, with defaults', () {
      expect(sideFormatOn(round([{'formatId': 'strokePlay'}])), isFalse);
      final scramble = sideSetupOf(round([{'formatId': 'scramble'}]))!;
      expect(scramble.isScramble, isTrue);
      expect(scramble.credits, isTrue);
      expect(scramble.minDrives, 0);
      expect(scramble.shares[2], [35, 15]);
      expect(sideFormatName(scramble), 'Scramble');
      final custom = sideSetupOf(round([
        {'formatId': 'scramble', 'config': {'minDrives': 3, 'credits': false, 'shares': {'2': [40, 10]}}},
      ]))!;
      expect(custom.minDrives, 3);
      expect(custom.credits, isFalse);
      expect(custom.shares[2], [40, 10]);
      expect(custom.shares[3], [30, 20, 10]);
      final alt = sideSetupOf(round([{'formatId': 'alternateShot', 'config': {'variant': 'double', 'allowancePercent': 50}}]))!;
      expect(sideFormatName(alt), 'Double alternate shot');
      expect(sideFormatLine(alt), contains('50% of the two handicaps'));
      expect(sideFormatName(sideSetupOf(round([{'formatId': 'alternateShot'}]))!), 'Alternate shot');
    });

    test('the formats sent are the whole list', () {
      expect(sideFormatsFor('scramble', {'minDrives': 2}), [
        {'formatId': 'scramble', 'config': {'minDrives': 2}},
      ]);
      expect(sideFormatsOff(), [
        {'formatId': 'strokePlay'},
      ]);
    });
  });

  group('whose shot was used', () {
    test('a par 3 has no drive row, and a drive that reached the green is one row', () {
      expect(creditSlots(4, droveGreen: false), ['drive', 'approach', 'putt']);
      expect(creditSlots(3, droveGreen: false), ['approach', 'putt']);
      expect(creditSlots(5, droveGreen: true), ['drive', 'putt']);
      expect(creditSlotLabel('drive', droveGreen: true), 'Drove the green');
    });

    test('the drove-the-green button is up front on a short par 4 only', () {
      expect(shortHole(4, 310), isTrue);
      expect(shortHole(4, 330), isFalse);
      expect(shortHole(5, 300), isFalse);
      expect(shortHole(4, null), isFalse);
    });

    test('what goes in the submission', () {
      expect(CreditsDraft().toMap(), isNull);
      expect(CreditsDraft(drive: 'a', approach: 'b', putt: 'c').toMap(), {'drive': 'a', 'approach': 'b', 'putt': 'c'});
      // Drove the green: the approach is the driver's, so only the flag goes.
      expect(CreditsDraft(drive: 'a', approach: 'a', putt: 'b', droveGreen: true).toMap(), {'drive': 'a', 'droveGreen': true, 'putt': 'b'});
      expect(CreditsDraft(extras: ['a', 'a']).toMap(), {'extras': ['a', 'a']});
    });

    test('reads saved credits back, and compares them', () {
      final saved = creditsFromMap({'drive': 'a', 'droveGreen': true, 'putt': 'b'});
      expect(saved.approach, 'a');
      expect(saved.droveGreen, isTrue);
      expect(saved.sameAs(creditsFromMap({'drive': 'a', 'droveGreen': true, 'putt': 'b'})), isTrue);
      expect(saved.sameAs(CreditsDraft(drive: 'a', putt: 'b')), isFalse);
      expect(creditsFromMap(null).isEmpty, isTrue);
      expect(creditsSummary(CreditsDraft(drive: 'a', approach: 'b', putt: 'b'), name), 'Jake drive, Sam approach, Sam putt');
      expect(creditsSummary(saved, name), 'Jake drove the green, Sam putt');
    });
  });

  group('the board', () {
    final standings = {
      'rows': [
        {'sideId': 's1', 'handicap': 4},
      ],
      'awards': {
        'bySide': {
          's1': {
            'mvp': {'playerIds': ['b'], 'count': 7},
            'bigStick': {'playerIds': ['a'], 'count': 3},
            'seedPlanter': {'playerIds': ['b'], 'count': 1},
            'putter': {'playerIds': ['c', 'a'], 'count': 3},
            'vibes': {'playerIds': ['c'], 'count': 0},
            'birdieMaker': null,
            'witnessProtection': {'playerIds': ['c'], 'count': 4},
          },
        },
        'field': {
          'mvp': {'playerIds': ['a'], 'count': 9},
        },
        'evenSteven': {'sideIds': ['s1'], 'gap': 1},
        'stories': [],
      },
      'drives': {
        's1': [
          {'playerId': 'a', 'used': 2, 'needed': 0, 'remaining': 5, 'state': 'ok'},
          {'playerId': 'b', 'used': 0, 'needed': 2, 'remaining': 2, 'state': 'tight'},
          {'playerId': 'c', 'used': 0, 'needed': 2, 'remaining': 1, 'state': 'short'},
        ],
      },
    };

    test('the side handicap', () {
      expect(sideHandicapOf(standings, 's1'), 4);
      expect(sideHandicapOf(standings, 'nope'), isNull);
      expect(sideHandicapOf(null, 's1'), isNull);
    });

    test('award lines, in words', () {
      final lines = awardLines(standings['awards'] as Map, name, sideId: 's1');
      expect([for (final l in lines) l.title], ['MVP', 'Big stick', 'Seed planter', 'The Putter', 'Vibes guy', 'Witness protection']);
      expect(lines[0].text, 'Sam · 7 shots used');
      expect(lines[1].text, 'Jake · 3 drives used');
      expect(lines[2].text, 'Sam · 1 approach shot used');
      expect(lines[3].text, 'Mike and Jake · 3 putts used');
      expect(lines[4].text, 'Mike · no shots used');
      expect(lines[5].text, 'Mike · 4 holes in a row without a shot used');
      expect(awardLines(standings['awards'] as Map, name).single.text, 'Jake · 9 shots used');
      expect(awardLines(null, name, sideId: 's1'), isEmpty);
      expect(awardLines(standings['awards'] as Map, name, sideId: 'other'), isEmpty);
    });

    test('even steven', () {
      expect(evenStevenLine(standings['awards'] as Map, (id) => 'Jake & Sam'), 'Jake & Sam · no more than 1 shot between the most and fewest used');
      expect(evenStevenLine({'evenSteven': {'sideIds': ['s1'], 'gap': 0}}, (id) => 'X'), 'X · everyone used exactly the same number of shots');
      expect(evenStevenLine({}, (id) => 'X'), isNull);
    });

    test('the minimum drives count', () {
      final lines = driveLines(standings, 's1', name, 2);
      expect(lines.map((l) => l.state), ['ok', 'tight', 'short']);
      expect(lines[0].text, 'Jake: 2 of 2 drives.');
      expect(lines[1].text, 'Sam: 0 of 2 drives. Must drive on every hole left (2).');
      expect(lines[2].text, 'Mike: 0 of 2 drives, only 1 hole left. Out of reach.');
      expect(driveLines(standings, 'nope', name, 2), isEmpty);
    });

    test('a story, in the board and in the feed', () {
      final story = {'sideId': 's1', 'hole': 7, 'par': 5, 'strokes': 3, 'toPar': -2, 'credits': {'drive': 'a', 'approach': 'b', 'putt': 'c'}};
      expect(storyLine(story, name), "Hole 7, par 5: eagle. Jake's drive, Sam's approach and Mike's putt.");
      expect(
        storyLine({'hole': 3, 'par': 4, 'strokes': 3, 'credits': {'drive': 'a', 'droveGreen': true, 'putt': 'b'}}, name),
        "Hole 3, par 4: birdie. Jake's drive found the green and Sam's putt.",
      );
      expect(storyLine({'hole': 2, 'par': 3, 'strokes': 1, 'credits': {'approach': 'c'}}, name), "Hole 2, par 3: hole in one. Mike's approach.");
      final event = FeedEvent.fromMap('e1', {
        'type': 'side_hole_story',
        'category': 'moments',
        'actorId': 'a',
        'data': {'number': 1, 'playerIds': ['a', 'b'], ...story},
      });
      expect(event.people(), containsAll(['a', 'b']));
      expect(describeEvent(event, name), "Jake & Sam, Round 1. Hole 7, par 5: eagle. Jake's drive, Sam's approach and Mike's putt.");
    });

    test('players who are on no side', () {
      expect(playersWithoutSide(['a', 'b', 'c'], [{'id': 's1', 'playerIds': ['a', 'b']}]), ['c']);
      expect(playersWithoutSide(['a', 'b'], null), ['a', 'b']);
      expect(sideTitle(['Jake', 'Sam']), 'Jake & Sam');
    });
  });
}
