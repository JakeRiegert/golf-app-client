import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/recap_model.dart';

String name(String id) => const {'jake': 'Jake', 'sam': 'Sam', 'alex': 'Alex'}[id] ?? id;

void main() {
  test('a round has a recap once it has ended', () {
    expect(recapReady({'status': 'finalized'}), isTrue);
    expect(recapReady({'status': 'live'}), isFalse);
    expect(recapReady({'status': 'cancelled'}), isFalse);
    // One-ball rounds have no recap yet.
    expect(recapReady({'status': 'finalized', 'formats': [{'formatId': 'scramble'}]}), isFalse);
    expect(recapReady({'status': 'finalized', 'formats': [{'formatId': 'alternateShot'}]}), isFalse);
  });

  test('lists read as sentences', () {
    expect(listWords(['a']), 'a');
    expect(listWords(['a', 'b']), 'a and b');
    expect(listWords(['a', 'b', 'c']), 'a, b and c');
    expect(holesWords([4]), 'hole 4');
    expect(holesWords([4, 12, 16]), 'holes 4, 12 and 16');
  });

  test('averages to par drop trailing zeros', () {
    expect(averageToPar(0.4), '+0.4');
    expect(averageToPar(-1.25), '-1.25');
    expect(averageToPar(2), '+2');
    expect(averageToPar(0), 'E');
    expect(averageToPar(null), '-');
  });

  test('winner lines say who, the score and the margin', () {
    expect(winnerLine({'playerIds': ['jake'], 'total': 74, 'toPar': 2, 'margin': 3}, 'Gross', name), 'Gross: Jake, 74 (+2), by 3 strokes');
    expect(winnerLine({'playerIds': ['jake'], 'total': 74, 'toPar': 2, 'margin': 1}, 'Gross', name), 'Gross: Jake, 74 (+2), by 1 stroke');
    expect(winnerLine({'playerIds': ['jake', 'sam'], 'total': 70, 'toPar': -2, 'margin': 2}, 'Net', name), 'Net: Jake and Sam tied, 70 (-2)');
    expect(winnerLine({'playerIds': ['jake'], 'total': 70, 'toPar': 0, 'margin': null}, 'Net', name), 'Net: Jake, 70 (E)');
    expect(winnerLine(null, 'Net', name), isNull);
    expect(winnerLine({'playerIds': [], 'total': 0, 'toPar': 0}, 'Net', name), isNull);
  });

  test('toughest and easiest holes, and the halves', () {
    expect(hardestEasiest({'toughest': [4], 'easiest': [9, 13]}), 'Toughest: hole 4. Easiest: holes 9 and 13.');
    expect(hardestEasiest({'toughest': [], 'easiest': []}), '');
    expect(halvesLine({'front': 0.8, 'back': 1.2}), 'Front half averaged +0.8 to par, back half +1.2.');
    expect(halvesLine({'front': null, 'back': null}), '');
  });

  test('counts, highlights and listed players', () {
    expect(countsLine({'eagle': 1, 'birdie': 12, 'par': 80, 'bogey': 50, 'double': 11}), '1 eagle or better · 12 birdies · 80 pars · 50 bogeys · 11 doubles or worse');
    expect(countsLine({'eagle': 0, 'birdie': 1, 'par': 1, 'bogey': 1, 'double': 1}), '0 eagles or better · 1 birdie · 1 par · 1 bogey · 1 double or worse');
    expect(highlightLine({'playerId': 'jake', 'hole': 3, 'strokes': 3, 'par': 4, 'bucket': 'birdie'}, name), 'Jake birdied hole 3 (3 on a par 4)');
    expect(highlightLine({'playerId': 'sam', 'hole': 5, 'strokes': 2, 'par': 4, 'bucket': 'eagle'}, name), 'Sam made an eagle or better on hole 5 (2 on a par 4)');
    expect(listedPlayers({'strokes': 3, 'playerIds': ['jake', 'sam'], 'more': 0}, name), 'Jake and Sam');
    expect(listedPlayers({'strokes': 3, 'playerIds': ['jake', 'sam'], 'more': 2}, name), 'Jake, Sam and 2 more');
    expect(listedPlayers(null, name), '-');
  });

  test('personal recap words', () {
    expect(vsFieldWords(-0.7), '0.7 better');
    expect(vsFieldWords(1.3), '1.3 worse');
    expect(vsFieldWords(0), 'level');
    expect(vsFieldWords(null), '-');
    expect(bestWorstLine('Best hole', {'hole': 7, 'toPar': -1, 'vsField': -0.9}), 'Best hole: hole 7 (birdie), 0.9 better than the field.');
    expect(bestWorstLine('Worst hole', {'hole': 12, 'toPar': 3, 'vsField': null}), 'Worst hole: hole 12 (+3).');
    expect(bestWorstLine('Best hole', null), '');
    expect(halfLine('Front', {'holes': 9, 'strokes': 41, 'toPar': 5}), 'Front: 41 (+5) over 9 holes');
    expect(halfLine('Back', null), isNull);
    expect(resultLine('Gross', {'total': 78, 'toPar': 6, 'rank': 5, 'tied': false}), 'Gross 78 (+6), 5th');
    expect(resultLine('Net', {'total': 70, 'toPar': -2, 'rank': 1, 'tied': true}), 'Net 70 (-2), tied 1st');
    expect(resultLine('Net', null), isNull);
    expect([for (final n in [1, 2, 3, 4, 11, 12, 13, 21, 22, 101, 111]) ordinal(n)], ['1st', '2nd', '3rd', '4th', '11th', '12th', '13th', '21st', '22nd', '101st', '111th']);
  });

  test('the skins section of the recap', () {
    final skins = {
      'totalSkins': 5,
      'standings': [
        {'playerId': 'jake', 'skins': 3},
        {'playerId': 'sam', 'skins': 2},
      ],
      'biggest': {'hole': 9, 'playerId': 'jake', 'skins': 2},
      'deadCarry': 1,
    };
    expect(skinsSummary(skins, name), '5 skins won: Jake 3 and Sam 2. Biggest: hole 9, Jake, 2 skins. 1 skin was still carried after the last hole, so nobody got it.');
    expect(skinsSummary({'totalSkins': 0}, name), 'No skins were won.');
    expect(
      skinsMoneyLines({
        'players': [
          {'playerId': 'sam', 'netCents': -500},
          {'playerId': 'jake', 'netCents': 1500},
          {'playerId': 'alex', 'netCents': -1000},
        ],
      }, name),
      [r'Jake +$15', r'Sam -$5', r'Alex -$10'],
    );
  });
}
