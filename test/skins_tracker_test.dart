import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/round_mode/blocks.dart';
import 'package:golf_app_client/round_mode/rm_theme.dart';
import 'package:golf_app_client/round_mode/skins_card.dart';
import 'package:golf_app_client/skins_tracker_model.dart';

// The Part 28 day 1 skins: ten skins at $4, Jake 4, Kim 3, Alex 2, Lee 1, eight players paid $5 in.
Map<String, dynamic> field() {
  const winners = {2: 'jake', 3: 'kim', 4: 'jake', 6: 'jake', 7: 'lee', 8: 'kim', 12: 'alex', 13: 'jake', 14: 'alex', 17: 'kim'};
  return {
    'status': 'final',
    'scoring': 'net',
    'totalSkins': 10,
    'holes': [
      for (var h = 1; h <= 18; h++)
        winners.containsKey(h)
            ? {'hole': h, 'status': 'won', 'winnerId': winners[h], 'skins': 1, 'score': 3, 'leaders': [winners[h]], 'carries': false}
            : {'hole': h, 'status': 'tied', 'score': 4, 'leaders': ['sam', 'max'], 'carries': false},
    ],
  };
}

Map<String, dynamic> money() {
  const counts = {'jake': 4, 'kim': 3, 'alex': 2, 'lee': 1, 'sam': 0, 'pat': 0, 'dana': 0, 'max': 0};
  return {
    'potCents': 4000,
    'perSkinCents': 400,
    'balances': {for (final e in counts.entries) e.key: {'paidIn': 500, 'winnings': e.value * 400, 'net': e.value * 400 - 500}},
  };
}

void main() {
  group('settled through', () {
    SkinsTracker live(List<Map<String, dynamic>> holes) => SkinsTracker.from({'status': 'live', 'scoring': 'net', 'totalSkins': 0, 'holes': holes}, null);
    Map<String, dynamic> won(int h) => {'hole': h, 'status': 'won', 'winnerId': 'jake', 'skins': 1, 'score': 3, 'leaders': ['jake'], 'carries': false};
    Map<String, dynamic> open(int h) => {'hole': h, 'status': 'open', 'waitingOn': 2, 'leaders': [], 'carries': false};

    test('counts the holes up to the first one still waiting on scores', () {
      expect(live([won(1), won(2), won(3), open(4), won(5)]).settledThru, 3);
    });

    test('is null when the first hole is still waiting, and the last hole when none are', () {
      expect(live([open(1), open(2)]).settledThru, isNull);
      expect(live([won(1), won(2)]).settledThru, 2);
    });
  });

  group('tracker numbers', () {
    final t = SkinsTracker.from(field(), money());

    test('each line starts at minus the entry and ends on the server\'s net', () {
      expect(t.series['jake']!.first, -500);
      expect(t.series['jake']!.last, 1100);
      expect(t.series['kim']!.last, 700);
      expect(t.series['lee']!.last, -100);
      expect(t.series['sam']!.last, -500);
      expect(t.series['jake']!.length, 19);
    });

    test('the line steps by one skin at the hole it was won', () {
      final jake = t.series['jake']!;
      expect(jake[1], -500); // hole 1: tied
      expect(jake[2], -100); // hole 2: first skin
      expect(jake[3], -100);
      expect(jake[4], 300); // hole 4
    });

    test('players are ordered best money first and skins are counted', () {
      expect(t.order.take(4), ['jake', 'kim', 'alex', 'lee']);
      expect(t.skinsBy, {'jake': 4, 'kim': 3, 'alex': 2, 'lee': 1});
      expect(t.totalSkins, 10);
      expect(t.isFinal, isTrue);
    });

    test('a spectator gets skins counted, never money', () {
      final s = SkinsTracker.from(field(), null);
      expect(s.moneyKnown, isFalse);
      expect(s.series['jake']!.last, 4);
      expect(s.series.containsKey('sam'), isFalse);
    });

    test('a carry stacks skins on one hole and the bar scale follows', () {
      final f = field();
      (f['holes'] as List)[4] = {'hole': 5, 'status': 'won', 'winnerId': 'jake', 'skins': 3, 'score': 3, 'leaders': ['jake'], 'carries': false};
      final c = SkinsTracker.from(f, null);
      expect(c.mostAtStake, 3);
      expect(c.skinsBy['jake'], 7);
    });

    test('no skins won at all leaves everyone square', () {
      final f = {'status': 'live', 'scoring': 'net', 'totalSkins': 0, 'holes': [{'hole': 1, 'status': 'tied', 'score': 4, 'leaders': ['jake'], 'carries': false}]};
      final m = {'potCents': 1000, 'perSkinCents': 0, 'balances': {'jake': {'paidIn': 500, 'winnings': 500, 'net': 0}, 'sam': {'paidIn': 500, 'winnings': 500, 'net': 0}}};
      final z = SkinsTracker.from(f, m);
      expect(z.series['jake'], [0, 0]);
    });
  });

  group('blocks', () {
    Widget host(Widget child) => MaterialApp(theme: roundModeTheme(), home: Scaffold(body: SingleChildScrollView(child: Padding(padding: const EdgeInsets.all(16), child: child))));

    testWidgets('a game card shows its title and opens when tapped', (tester) async {
      var opened = 0;
      await tester.pumpWidget(host(RmGameCard(color: Colors.amber, title: 'SKINS · NET', status: 'LIVE', onTap: () => opened++, child: const Text('inside'))));
      expect(find.text('SKINS · NET'), findsOneWidget);
      expect(find.text('LIVE'), findsOneWidget);
      await tester.tap(find.text('inside'));
      expect(opened, 1);
    });

    testWidgets('the three-score row puts the status between the two scores', (tester) async {
      await tester.pumpWidget(host(const ThreeScore(leftName: 'Jake', leftScore: '1', rightName: 'Dana', rightScore: '0', middle: '5&4')));
      expect(find.text('Jake'), findsOneWidget);
      expect(find.text('5&4'), findsOneWidget);
      final left = tester.getCenter(find.text('1')).dx;
      final mid = tester.getCenter(find.text('5&4')).dx;
      final right = tester.getCenter(find.text('0')).dx;
      expect(left < mid && mid < right, isTrue);
    });

    testWidgets('hole tiles, chips and bars draw without overflow', (tester) async {
      await tester.pumpWidget(host(Column(children: const [
        SizedBox(width: 40, child: HoleTile(hole: 12, mark: 'A', color: Colors.pink)),
        MoneyChip(label: 'Kim', amount: '+\$7', color: Colors.purple),
        BarRow(label: 'Jake', value: '50', fraction: 1, color: Colors.blue),
      ])));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('+\$7', findRichText: true), findsOneWidget);
    });

    testWidgets('the skins detail screen shows the money and a row for every hole at phone width', (tester) async {
      tester.view.physicalSize = const Size(375, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final t = SkinsTracker.from(field(), money());
      await tester.pumpWidget(MaterialApp(theme: roundModeTheme(), home: SkinsDetailPage(tracker: t, uid: 'jake', title: 'SKINS · NET')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('+\$11'), findsWidgets);
      expect(find.text('HOLE BY HOLE'), findsOneWidget);
    });

    testWidgets('a header sits above the holes and a footer below them', (tester) async {
      tester.view.physicalSize = const Size(375, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final t = SkinsTracker.from(field(), money());
      await tester.pumpWidget(MaterialApp(
        theme: roundModeTheme(),
        home: SkinsDetailPage(tracker: t, uid: 'jake', title: 'GROUP SKINS', header: const Text('THE HEADER'), footer: const Text('THE FOOTER')),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final header = tester.getTopLeft(find.text('THE HEADER')).dy;
      final holes = tester.getTopLeft(find.text('HOLE BY HOLE')).dy;
      final footer = tester.getTopLeft(find.text('THE FOOTER')).dy;
      expect(header, lessThan(holes));
      expect(footer, greaterThan(holes));
    });
  });
}
