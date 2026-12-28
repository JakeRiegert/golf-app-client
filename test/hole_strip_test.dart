import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/round_mode/hole_strip.dart';
import 'package:golf_app_client/round_mode/rm_model.dart';
import 'package:golf_app_client/round_mode/rm_theme.dart';

Widget host(int current, List<int> holes, List<int> picked, {Map<int, bool> done = const {}}) => MaterialApp(
  theme: roundModeTheme(),
  home: Scaffold(
    body: StatefulBuilder(
      builder: (context, setState) => HoleStrip(holes: holes, current: current, done: done, parOf: (h) => 4, onPick: (h) => picked.add(h)),
    ),
  ),
);

void main() {
  proportionTests();
  syncTests();
  final eighteen = [for (var h = 1; h <= 18; h++) h];

  test('which half a hole is in, and what the half is called', () {
    final halves = splitNines(eighteen);
    expect(halfOf(halves, 3), 0);
    expect(halfOf(halves, 12), 1);
    expect(nineLabel(halves[0]), 'FRONT NINE');
    expect(nineLabel(halves[1]), 'BACK NINE');
    expect(nineLabel([10, 11, 12]), 'BACK NINE'); // a nine-hole round that starts at 10
  });

  testWidgets('an 18-hole round opens on the front nine with a Back 9 button on the right', (tester) async {
    await tester.pumpWidget(host(3, eighteen, []));
    expect(find.text('FRONT NINE'), findsOneWidget);
    expect(find.byKey(const ValueKey('hole-chip-9')), findsOneWidget);
    expect(find.byKey(const ValueKey('strip-nav-back')), findsOneWidget);
    expect(find.byKey(const ValueKey('strip-nav-front')), findsNothing);
  });

  testWidgets('Back 9 moves the whole row, then Front 9 brings it back', (tester) async {
    await tester.pumpWidget(host(3, eighteen, []));
    await tester.tap(find.byKey(const ValueKey('strip-nav-back')));
    await tester.pumpAndSettle();
    expect(find.text('BACK NINE'), findsOneWidget);
    expect(find.byKey(const ValueKey('hole-chip-10')), findsOneWidget);
    expect(find.byKey(const ValueKey('strip-nav-front')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('strip-nav-front')));
    await tester.pumpAndSettle();
    expect(find.text('FRONT NINE'), findsOneWidget);
  });

  testWidgets('swiping the row moves it too, and a chip reports its hole', (tester) async {
    final picked = <int>[];
    await tester.pumpWidget(host(3, eighteen, picked));
    await tester.drag(find.byKey(const ValueKey('hole-strip-pages')), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(find.text('BACK NINE'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('hole-chip-12')));
    expect(picked, [12]);
  });

  testWidgets('when the current hole moves to the back nine the row follows, and it starts there for a back-nine hole', (tester) async {
    await tester.pumpWidget(host(9, eighteen, []));
    expect(find.text('FRONT NINE'), findsOneWidget);
    await tester.pumpWidget(host(10, eighteen, []));
    await tester.pumpAndSettle();
    expect(find.text('BACK NINE'), findsOneWidget);
    await tester.pumpWidget(host(14, eighteen, []));
    expect(find.text('BACK NINE'), findsOneWidget);
  });

  testWidgets('a nine-hole round is one row with no other-nine button', (tester) async {
    await tester.pumpWidget(host(1, [for (var h = 1; h <= 9; h++) h], []));
    expect(find.text('FRONT NINE'), findsOneWidget);
    expect(find.byKey(const ValueKey('strip-nav-back')), findsNothing);
    expect(find.byKey(const ValueKey('strip-nav-front')), findsNothing);
  });
}

void syncTests() {
  final eighteen = [for (var h = 1; h <= 18; h++) h];
  Widget at(int token) => MaterialApp(
    theme: roundModeTheme(),
    home: Scaffold(body: HoleStrip(holes: eighteen, current: 5, done: const {}, parOf: (h) => 4, onPick: (_) {}, syncToken: token)),
  );

  testWidgets('a new sync token brings the current hole\'s nine back after the row was swiped away', (tester) async {
    await tester.pumpWidget(at(0));
    await tester.drag(find.byKey(const ValueKey('hole-strip-pages')), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(find.text('BACK NINE'), findsOneWidget); // swiped away from hole 5's nine
    await tester.pumpWidget(at(0));
    await tester.pumpAndSettle();
    expect(find.text('BACK NINE'), findsOneWidget); // same hole, same token: it is left where you put it
    await tester.pumpWidget(at(1));
    await tester.pumpAndSettle();
    expect(find.text('FRONT NINE'), findsOneWidget); // a jump to hole 5 again shows the front nine
  });
}

void proportionTests() {
  final eighteen = [for (var h = 1; h <= 18; h++) h];
  Widget at() => MaterialApp(
    theme: roundModeTheme(),
    home: Scaffold(body: HoleStrip(holes: eighteen, current: 5, done: const {}, parOf: (h) => 4, onPick: (_) {})),
  );

  test('the end button is a fixed share of the row and the type follows its button, within limits', () {
    final small = StripSizes.forWidth(320, twoHalves: true);
    final big = StripSizes.forWidth(768, twoHalves: true);
    expect(small.navWidth / small.holeWidth, closeTo(1.7, 0.001));
    expect(big.navWidth / big.holeWidth, closeTo(1.7, 0.001));
    expect(small.navLabel, lessThanOrEqualTo(big.navLabel));
    expect(small.navLabel, greaterThanOrEqualTo(11)); // never too small to read
    expect(big.navLabel, lessThanOrEqualTo(15)); // never silly big
    expect(small.chipHeight, inInclusiveRange(58, 78));
    // A single nine uses the whole row for its nine buttons.
    final one = StripSizes.forWidth(375, twoHalves: false);
    expect(one.holeWidth * 9, closeTo(375, 0.001));
  });

  for (final width in [360.0, 375.0, 414.0, 768.0]) {
    testWidgets('at $width px wide the end button is the same share of the row and names the holes behind it', (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(at());
      final nav = tester.getSize(find.byKey(const ValueKey('strip-nav-back')));
      final hole = tester.getSize(find.byKey(const ValueKey('hole-chip-1')));
      expect(nav.width / width, inInclusiveRange(0.14, 0.17));
      expect(nav.width / hole.width, inInclusiveRange(1.6, 1.85));
      expect(find.text('BACK 9'), findsOneWidget);
      expect(find.text('10–18 ›'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('strip-nav-back')));
      await tester.pumpAndSettle();
      expect(find.text('FRONT 9'), findsOneWidget);
      expect(find.text('‹ 1–9'), findsOneWidget);
    });
  }
}
