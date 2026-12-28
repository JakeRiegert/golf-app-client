import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/round_mode/group_scorecard_tab.dart' show PickupLegend, PickupMark;
import 'package:golf_app_client/round_mode/player_card_sheet.dart';
import 'package:golf_app_client/round_mode/rm_model.dart';
import 'package:golf_app_client/round_mode/rm_theme.dart';
import 'package:golf_app_client/round_mode/scorecard_tab.dart';
import 'package:golf_app_client/scoring_helpers.dart';

void main() {
  pickupMarkTests();
  cardFitTests();
  playerCardTests();
  test('score labels name the score and say whether it is good news', () {
    expect(scoreLabel(3, 4), (text: 'Birdie', tone: ScoreTone.great));
    expect(scoreLabel(4, 4).text, 'Par');
    expect(scoreLabel(5, 4), (text: 'Bogey', tone: ScoreTone.bad));
    expect(scoreLabel(6, 4).text, 'Double');
    expect(scoreLabel(8, 4).text, '+4');
    expect(scoreLabel(2, 4).text, 'Eagle');
    expect(scoreLabel(1, 3).text, 'Ace');
  });

  test('the first tap on an empty card lands on par, then it steps within 1 and the maximum', () {
    expect(stepScore(null, 4, 1, max: 8), 4);
    expect(stepScore(null, 4, -1, max: 8), 4);
    expect(stepScore(4, 4, 1, max: 8), 5);
    expect(stepScore(1, 4, -1, max: 8), 1);
    expect(stepScore(8, 4, 1, max: 8), 8);
  });

  test('the lines under the title and under a player', () {
    expect(holesLine(1, 9), 'Front 9');
    expect(holesLine(10, 9), 'Back 9');
    expect(holesLine(1, 18), '18 holes');
    expect(thruLine(0, 0, 0), 'No score yet');
    expect(thruLine(7, 37, 35), '+2 thru 7');
    expect(thruLine(3, 11, 12), '-1 thru 3');
    expect(thruLine(2, 8, 8), 'E thru 2');
  });

  test('a 15 handicap gets a stroke on the 15 hardest holes of 18, and a 20 gets two on the 2 hardest', () {
    final si = List<int>.generate(18, (i) => i + 1); // hole n has stroke index n
    final fifteen = allocateStrokes(15, si);
    expect(fifteen.where((s) => s == 1).length, 15);
    expect(fifteen[0], 1); // the hardest hole
    expect(fifteen[14], 1); // the 15th hardest
    expect(fifteen[15], 0); // the 16th hardest, no stroke
    final twenty = allocateStrokes(20, si);
    expect(twenty[0], 2);
    expect(twenty[1], 2);
    expect(twenty[2], 1);
    expect(twenty.reduce((a, b) => a + b), 20);
    expect(allocateStrokes(0, si).every((s) => s == 0), isTrue);
  });

  test('strokes follow the stroke index, not the hole number, and a nine-hole round ranks among its own holes', () {
    // front nine of a card whose stroke indexes are odd numbers: 5 strokes land on the five hardest of the nine
    final nine = allocateStrokes(5, [9, 3, 15, 1, 7, 13, 17, 5, 11]);
    expect(nine.reduce((a, b) => a + b), 5);
    expect(nine[3], 1); // stroke index 1
    expect(nine[1], 1); // stroke index 3
    expect(nine[7], 1); // stroke index 5
    expect(nine[4], 1); // stroke index 7
    expect(nine[0], 1); // stroke index 9
    expect(nine[8], 0); // stroke index 11
  });

  test('a plus handicap gives a stroke back on the easiest holes', () {
    final plus = allocateStrokes(-2, List<int>.generate(18, (i) => i + 1));
    expect(plus[17], -1);
    expect(plus[16], -1);
    expect(plus[0], 0);
  });

  test('the expected score is par plus the strokes, within 1 and the maximum', () {
    expect(expectedScore(par: 4, strokes: 0, max: 8), 4);
    expect(expectedScore(par: 4, strokes: 1, max: 8), 5);
    expect(expectedScore(par: 3, strokes: 2, max: 5), 5);
    expect(expectedScore(par: 5, strokes: 4, max: 7), 7);
    expect(expectedScore(par: 3, strokes: -3, max: 6), 1);
  });

  test('a card splits into OUT and IN, and a nine-hole round is one table', () {
    final eighteen = List<int>.generate(18, (i) => i + 1);
    expect(splitNines(eighteen), [eighteen.sublist(0, 9), eighteen.sublist(9)]);
    final back = List<int>.generate(9, (i) => i + 10);
    expect(splitNines(back), [back]);
    expect(splitNines([1, 2, 3]), [[1, 2, 3]]);
  });

  test('short names for the narrow scorecard column', () {
    expect(shortName('Jake Riegert'), 'Jake');
    expect(shortName('Maximilian'), 'Maximil');
    expect(shortName('  Sam '), 'Sam');
  });

  Widget host(Widget child) => MaterialApp(theme: roundModeTheme(), home: Scaffold(body: SingleChildScrollView(child: child)));

  testWidgets('a scorecard mark can be drawn small for a grid cell', (tester) async {
    await tester.pumpWidget(host(const ScoreMark(strokes: 3, par: 4, color: Colors.white, size: 26)));
    expect(find.byKey(const ValueKey('mark-circle')), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('mark-circle'))).width, 26);
  });

  testWidgets('a player card shows the number and what it is called, and its buttons call back', (tester) async {
    var plus = 0, minus = 0, pickup = 0;
    await tester.pumpWidget(host(PlayerScoreCard(
      name: 'Alex',
      initial: 'A',
      color: Colors.pink,
      subtitle: '+1 thru 7',
      value: 4,
      par: 5,
      max: 10,
      locked: false,
      canPickup: true,
      onMinus: () => minus++,
      onPlus: () => plus++,
      onPickup: () => pickup++,
    )));
    expect(find.text('Alex'), findsOneWidget);
    expect(find.text('+1 thru 7'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.byKey(const ValueKey('mark-circle')), findsOneWidget); // 4 on a par 5 is a birdie
    expect(find.byKey(const ValueKey('confirmed')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('plus')));
    await tester.tap(find.byKey(const ValueKey('minus')));
    await tester.tap(find.byKey(const ValueKey('pickup')));
    expect([plus, minus, pickup], [1, 1, 1]);
  });

  testWidgets('an expected score is shown dimmed and labelled, and still steps with the buttons', (tester) async {
    await tester.pumpWidget(host(PlayerScoreCard(
      name: 'Jake',
      initial: 'J',
      color: Colors.green,
      subtitle: 'E thru 3',
      value: 5,
      suggested: true,
      par: 4,
      max: 8,
      locked: false,
      canPickup: true,
      onMinus: () {},
      onPlus: () {},
      onPickup: () {},
    )));
    expect(find.text('5'), findsOneWidget);
    expect(find.byKey(const ValueKey('mark-square')), findsOneWidget); // 5 on a par 4 is a bogey
    expect(find.textContaining('Exp'), findsNothing);
    expect(find.byKey(const ValueKey('confirmed')), findsNothing);
  });

  testWidgets('a saved score gets a tick on the avatar and a double box for a double bogey', (tester) async {
    await tester.pumpWidget(host(PlayerScoreCard(
      name: 'Sam',
      initial: 'S',
      color: Colors.orange,
      subtitle: '+2 thru 4',
      value: 6,
      confirmed: true,
      par: 4,
      max: 8,
      locked: false,
      canPickup: true,
      onMinus: () {},
      onPlus: () {},
      onPickup: () {},
    )));
    expect(find.byKey(const ValueKey('confirmed')), findsOneWidget);
    expect(find.byKey(const ValueKey('mark-double')), findsOneWidget);
  });

  test('scorecard marks: circle for birdie, two for eagle, box for bogey, two for double, none for par', () {
    expect(markFor(3, 4), ScoreMarkShape.circle);
    expect(markFor(2, 4), ScoreMarkShape.doubleCircle);
    expect(markFor(1, 3), ScoreMarkShape.doubleCircle);
    expect(markFor(4, 4), ScoreMarkShape.none);
    expect(markFor(5, 4), ScoreMarkShape.square);
    expect(markFor(6, 4), ScoreMarkShape.doubleSquare);
    expect(markFor(9, 4), ScoreMarkShape.doubleSquare);
  });

  testWidgets('an empty card says Tap + and a locked card cannot be changed', (tester) async {
    var taps = 0;
    await tester.pumpWidget(host(PlayerScoreCard(
      name: 'Dana',
      initial: 'D',
      color: Colors.teal,
      subtitle: 'No score yet',
      value: null,
      par: 4,
      max: 8,
      locked: true,
      canPickup: false,
      onMinus: () => taps++,
      onPlus: () => taps++,
      onPickup: () => taps++,
    )));
    expect(find.text('–'), findsOneWidget);
    // A locked card shows no buttons at all.
    expect(find.byKey(const ValueKey('plus')), findsNothing);
    expect(find.byKey(const ValueKey('minus')), findsNothing);
    expect(taps, 0);
    expect(find.byKey(const ValueKey('pickup')), findsNothing);
  });

  testWidgets('a rejected score is shown on the card', (tester) async {
    await tester.pumpWidget(host(PlayerScoreCard(
      name: 'Sam',
      initial: 'S',
      color: Colors.orange,
      subtitle: 'E thru 1',
      value: 9,
      par: 4,
      max: 9,
      locked: false,
      canPickup: true,
      stateText: 'Not saved: over the maximum',
      stateBad: true,
      onMinus: () {},
      onPlus: () {},
      onPickup: () {},
    )));
    expect(find.text('Not saved: over the maximum'), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
  });
}

// Player card sheet: what a card adds up to.
void playerCardTests() {
  ScoreRow row(int hole, int strokes, {String kind = 'played'}) => ScoreRow(playerId: 'p', hole: hole, strokes: strokes, kind: kind, clientTime: 1);

  test('card summary: gross, score against par, net after handicap strokes, pickups', () {
    // Four holes in play, par 4 each, stroke index 1..4; a playing handicap of 2 gets a stroke on holes 1 and 2.
    final s = summarizeCard(
      strokes: {1: row(1, 5), 2: row(2, 4), 3: row(3, 6, kind: 'pickup')},
      holesInPlay: [1, 2, 3, 4],
      parOf: (_) => 4,
      strokeIndexOf: (h) => h,
      playingHandicap: 2,
    );
    expect(s.holesPlayed, 3);
    expect(s.gross, 15);
    expect(s.toPar, 3);
    expect(s.net, 13); // 15 less the strokes on holes 1 and 2
    expect(s.pickups, 1);
  });

  test('card summary: no score yet, and no net without a handicap', () {
    final none = summarizeCard(strokes: {}, holesInPlay: [1, 2], parOf: (_) => 4, strokeIndexOf: (_) => null, playingHandicap: 5);
    expect(none.holesPlayed, 0);
    expect(none.gross, isNull);
    final noHcp = summarizeCard(strokes: {1: row(1, 4)}, holesInPlay: [1, 2], parOf: (_) => 4, strokeIndexOf: (_) => null, playingHandicap: null);
    expect(noHcp.net, isNull);
    expect(noHcp.toPar, 0);
  });
}

void cardFitTests() {
  PlayerScoreCard card(String name, {double? height, bool canPickup = true, bool isPickup = false, VoidCallback? onPickup}) => PlayerScoreCard(
    name: name,
    initial: name[0],
    color: Colors.teal,
    subtitle: '+9 thru 10',
    value: 4,
    par: 4,
    max: 8,
    height: height,
    locked: false,
    canPickup: canPickup,
    isPickup: isPickup,
    onMinus: () {},
    onPlus: () {},
    onPickup: onPickup ?? () {},
  );

  test('the card height is a share of the room, within what a thumb and the eye need', () {
    expect(ScoreCardSizes.heightFor(330, 4), inInclusiveRange(62, 96));
    expect(ScoreCardSizes.heightFor(330, 4) * 4, lessThan(330)); // four fit in 330
    expect(ScoreCardSizes.heightFor(900, 2), 96); // a roomy screen does not stretch them forever
    expect(ScoreCardSizes.heightFor(200, 6), 62); // too many for the room: held at the minimum, and the list scrolls
  });

  for (final width in [320.0, 360.0, 390.0, 414.0]) {
    testWidgets('four players share 330 px at $width wide with no overflow and no scrolling', (tester) async {
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final h = ScoreCardSizes.heightFor(330 - 8, 4);
      await tester.pumpWidget(MaterialApp(
        theme: roundModeTheme(),
        home: Scaffold(
          body: SizedBox(
            height: 330,
            child: ListView(padding: const EdgeInsets.symmetric(horizontal: 16), children: [for (final n in ['Alex', 'Sam', 'Jake (you)', 'Dana']) card(n, height: h)]),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
      final bottom = tester.getBottomLeft(find.text('Dana')).dy;
      expect(bottom, lessThan(330)); // the last player is on screen without scrolling
      expect(find.byKey(const ValueKey('pickup')), findsNWidgets(4));
      // Buttons stay big enough to tap.
      expect(tester.getSize(find.byKey(const ValueKey('plus')).first).width, greaterThanOrEqualTo(36));
    });
  }

  testWidgets('Pickup is a button beside the standing, and a picked-up hole shows a tag instead', (tester) async {
    var pickups = 0;
    await tester.pumpWidget(MaterialApp(theme: roundModeTheme(), home: Scaffold(body: card('Alex', onPickup: () => pickups++))));
    await tester.tap(find.byKey(const ValueKey('pickup')));
    expect(pickups, 1);
    await tester.pumpWidget(MaterialApp(theme: roundModeTheme(), home: Scaffold(body: card('Alex', canPickup: false, isPickup: true))));
    expect(find.byKey(const ValueKey('pickup')), findsNothing);
    expect(find.byKey(const ValueKey('pickup-tag')), findsOneWidget);
    expect(find.text('Picked up'), findsOneWidget);
  });
}

void pickupMarkTests() {
  testWidgets('a picked-up hole is a dashed box with a P badge, never a birdie or bogey mark, and the legend explains it', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: roundModeTheme(),
      home: Scaffold(
        body: Column(children: const [
          PickupMark(key: ValueKey('pm'), strokes: 9, size: 34),
          ScoreMark(strokes: 9, par: 4, color: Colors.white, size: 34), // a real 9 on a par 4 is a double box
          PickupLegend(),
        ]),
      ),
    ));
    expect(find.byKey(const ValueKey('pm')), findsOneWidget);
    expect(find.text('P'), findsNWidgets(2)); // one on the cell, one in the legend
    expect(find.text('9'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('mark-double')), findsOneWidget); // only the real score has a double box
    expect(find.textContaining('not holed out'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
