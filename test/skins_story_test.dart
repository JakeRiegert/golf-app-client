import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/round_mode/rm_theme.dart';
import 'package:golf_app_client/round_mode/skins_card.dart' show NetChartPainter;
import 'package:golf_app_client/round_mode/skins_rows.dart';
import 'package:golf_app_client/scoring_helpers.dart';
import 'package:golf_app_client/skins_event_model.dart';
import 'package:golf_app_client/skins_story_model.dart';
import 'package:golf_app_client/skins_tracker_model.dart';

ScoreRow row(String p, int h, int s) => ScoreRow(playerId: p, hole: h, strokes: s, kind: 'played', clientTime: 1);

Map<String, dynamic> hole(int n, String status, {String? winner, int skins = 1, bool grossBreak = false, bool carries = false, List<String> leaders = const [], int score = 4, int waitingOn = 0}) => {
      'hole': n,
      'status': status,
      'winnerId': ?winner,
      'skins': skins,
      'grossBreak': grossBreak,
      'carries': carries,
      'leaders': leaders,
      'score': score,
      'waitingOn': waitingOn,
    };

void main() {
  // Hole 1 par 5 (index 1), hole 2 par 4 (index 2), hole 3 par 4 (index 3). Ann has 1 stroke (hole 1), Bob scratch.
  final stories = buildHoleStories(
    holes: [1, 2, 3],
    parOf: (h) => h == 1 ? 5 : 4,
    strokeIndexOf: (h) => h,
    playingHandicaps: {'ann': 1, 'bob': 0},
    latest: {
      'ann': {1: row('ann', 1, 4), 2: row('ann', 2, 5), 3: row('ann', 3, 4)},
      'bob': {1: row('bob', 1, 3), 2: row('bob', 2, 4), 3: row('bob', 3, 4)},
    },
    net: true,
  );

  test('strokes land on the hardest holes and net is gross minus strokes', () {
    expect(stories[1]!.byPlayer['ann']!.strokes, 1);
    expect(stories[1]!.byPlayer['ann']!.net, 3);
    expect(stories[2]!.byPlayer['ann']!.strokes, 0);
    expect(stories[1]!.par, 5);
  });

  test('a gross game gives no strokes', () {
    final g = buildHoleStories(holes: [1], parOf: (_) => 4, strokeIndexOf: (h) => h, playingHandicaps: {'ann': 18}, latest: {'ann': {1: row('ann', 1, 4)}}, net: false);
    expect(g[1]!.byPlayer['ann']!.strokes, 0);
  });

  test('an eagle on a par 5 is named, with no net term when no strokes were received', () {
    final all = [SkinHole.fromMap(hole(1, 'won', winner: 'bob', score: 3, leaders: ['bob']))];
    final v = verdictFor(all[0], story: stories[1], all: all, index: 0);
    expect(v.grossTerm, 'Eagle');
    expect(v.netTerm, isNull);
    expect(v.kind, HoleKind.won);
  });

  test('a handicap win says the stroke made it a net birdie', () {
    final all = [SkinHole.fromMap(hole(1, 'won', winner: 'ann', score: 3, leaders: ['ann']))];
    final v = verdictFor(all[0], story: stories[1], all: all, index: 0);
    expect(v.grossTerm, 'Birdie');
    expect(v.netTerm, 'Eagle');
    expect(v.winner!.strokes, 1);
  });

  test('a low-gross tie-break names who tied at the same net', () {
    // Hole 3: Ann gets no stroke there; make Bob the one who gets it by giving Bob a handicap.
    final s = buildHoleStories(
      holes: [3],
      parOf: (_) => 4,
      strokeIndexOf: (h) => h,
      playingHandicaps: {'ann': 0, 'bob': 1},
      latest: {'ann': {3: row('ann', 3, 3)}, 'bob': {3: row('bob', 3, 4)}},
      net: true,
    );
    final all = [SkinHole.fromMap(hole(3, 'won', winner: 'ann', score: 3, grossBreak: true, leaders: ['ann', 'bob']))];
    final v = verdictFor(all[0], story: s[3], all: all, index: 0);
    expect(v.grossBreak, isTrue);
    expect(v.others.map((o) => o.id), ['bob']);
    expect(v.others.first.gross, 4);
  });

  test('a carried win lists the holes whose skins rode in', () {
    final all = [
      SkinHole.fromMap(hole(1, 'tied', carries: true, leaders: ['ann', 'bob'])),
      SkinHole.fromMap(hole(2, 'tied', carries: true, leaders: ['ann', 'bob'])),
      SkinHole.fromMap(hole(3, 'won', winner: 'bob', skins: 3, leaders: ['bob'])),
    ];
    final v = verdictFor(all[2], story: stories[3], all: all, index: 2);
    expect(v.carriedFrom, [1, 2]);
    expect(v.skins, 3);
    final tie = verdictFor(all[1], story: stories[2], all: all, index: 1);
    expect(tie.nextHole, 3);
    expect(tie.others.map((o) => o.id).toSet(), {'ann', 'bob'});
  });

  testWidgets('hole rows draw the golf words at phone width', (tester) async {
    tester.view.physicalSize = const Size(375, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final all = [
      SkinHole.fromMap(hole(1, 'won', winner: 'bob', score: 3, leaders: ['bob'])),
      SkinHole.fromMap(hole(2, 'tied', carries: true, leaders: ['ann', 'bob'])),
      SkinHole.fromMap(hole(3, 'won', winner: 'ann', skins: 2, score: 4, leaders: ['ann'])),
      SkinHole.fromMap(hole(4, 'open', waitingOn: 2)),
    ];
    final t = SkinsTracker.from({'status': 'live', 'scoring': 'net', 'totalSkins': 3, 'holes': [for (final h in [hole(1, 'won', winner: 'bob', score: 3, leaders: ['bob']), hole(2, 'tied', carries: true, leaders: ['ann', 'bob']), hole(3, 'won', winner: 'ann', skins: 2, score: 4, leaders: ['ann']), hole(4, 'open', waitingOn: 2)]) h]}, null);
    await tester.pumpWidget(MaterialApp(
      theme: roundModeTheme(),
      home: Scaffold(
        body: ListView(children: [
          for (var i = 0; i < all.length; i++)
            SkinHoleRow(verdict: verdictFor(all[i], story: stories[i + 1], all: all, index: i), tracker: t, uid: 'ann', name: (id) => id == 'ann' ? 'You' : 'Bob', selected: null),
        ]),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('EAGLE', findRichText: true), findsOneWidget);
    expect(find.textContaining('CARRIES', findRichText: true), findsOneWidget);
    expect(find.textContaining('2 SKINS', findRichText: true), findsOneWidget);
    expect(find.textContaining('Carried from holes 1', findRichText: true), findsNothing);
    expect(find.textContaining('TO SCORE', findRichText: true), findsOneWidget);
  });

  test('tapping on a dot names its hole, tapping a line alone picks the player, empty space picks nobody', () {
    final painter = NetChartPainter(
      series: {'a': [0, 0, 400, 400], 'b': [0, 0, 0, 0]},
      colors: const {},
      highlight: 'a',
      zeroLine: Colors.grey,
      textColor: Colors.grey,
      money: true,
    );
    const size = Size(300, 200);
    // Recompute where the dot at hole 2 sits: x = 44 + 2/3 * (300 - 54), y at the top value.
    const dotX = 44 + 2 / 3 * (300 - 54);
    final onDot = painter.idAt(size, const Offset(dotX, 10));
    expect(onDot.id, 'a');
    expect(onDot.point, 2);
    final onLine = painter.idAt(size, const Offset(dotX + 40, 10));
    expect(onLine.id, 'a');
    expect(onLine.point, isNull);
    final empty = painter.idAt(size, const Offset(250, 100));
    expect(empty.id, isNull);
  });

  group('event ticker', () {
    SkinsTracker round(Map<int, String> winners, {int paid = 500, int per = 400, required bool final_}) {
      final holes = [
        for (var h = 1; h <= 4; h++)
          winners.containsKey(h) ? hole(h, 'won', winner: winners[h], leaders: [winners[h]!]) : hole(h, final_ ? 'tied' : 'open', leaders: ['jake', 'kim'], waitingOn: final_ ? 0 : 1),
      ];
      final won = {for (final id in ['jake', 'kim']) id: winners.values.where((w) => w == id).length};
      return SkinsTracker.from({
        'status': final_ ? 'final' : 'live',
        'scoring': 'net',
        'totalSkins': winners.length,
        'holes': holes,
      }, {
        'potCents': paid * 2,
        'perSkinCents': per,
        'balances': {for (final e in won.entries) e.key: {'paidIn': paid, 'winnings': e.value * per, 'net': e.value * per - paid}},
      });
    }

    test('each round drops by the entry at its first hole and carries the earlier total forward', () {
      final r1 = round({1: 'jake', 2: 'jake', 3: 'kim'}, final_: true);
      final r2 = round({2: 'kim'}, final_: true);
      final e = EventSkins.from([EventRound(number: 1, tracker: r1), EventRound(number: 2, tracker: r2)]);
      final jake = e.series['jake']!;
      expect(jake.length, 10);
      expect(jake.first, -500);
      expect(jake[4], 300); // r1 final: 2 skins * 400 - 500
      // round 2 begins five dollars lower than round 1 ended, and jake wins nothing in round 2
      expect(jake[5], -200);
      expect(jake.last, -200);
      expect(e.finalOf('kim'), -200); // -100 after round 1, then -500 entry + 400 for hole 2
      expect(e.rings, [0, 5]);
      expect(e.xs.last, 8);
      expect(e.dividers.map((d) => d.label), ['Round 1', 'Round 2']);
      expect(e.roundNet['jake'], [300, -500]);
    });

    test('winning hole one lifts the line back up in the same step', () {
      final r1 = round({1: 'jake'}, final_: true);
      final r2 = round({1: 'jake'}, final_: true);
      final e = EventSkins.from([EventRound(number: 1, tracker: r1), EventRound(number: 2, tracker: r2)]);
      final jake = e.series['jake']!;
      // r1 ends at -100 (-500 entry + 400); r2 entry takes it to -600 then hole 1 brings it to -200.
      expect(jake[4], -100);
      expect(jake[5], -600);
      expect(jake[6], -200);
    });

    test('a hole still waiting is dashed and a finished one is solid', () {
      final r1 = round({1: 'jake'}, final_: false);
      final e = EventSkins.from([EventRound(number: 1, tracker: r1)]);
      expect(e.dashed, [false, true, true, true]);
      expect(r1.hasOpenHoles, isTrue);
    });

    test('a point on the line says which round and hole it is', () {
      final r1 = round({1: 'jake', 3: 'kim'}, final_: true);
      final r2 = round({2: 'jake'}, final_: true);
      final e = EventSkins.from([EventRound(number: 1, tracker: r1), EventRound(number: 2, tracker: r2)]);
      expect(e.eventPoint(1), (round: 1, hole: 1));
      expect(e.eventPoint(4), (round: 1, hole: 4));
      expect(e.eventPoint(5), isNull); // round 2's entry point
      expect(e.eventPoint(7), (round: 2, hole: 2));
      expect(e.eventPoint(99), isNull);
    });

    test('players missing from a round hold their line flat', () {
      final r1 = round({1: 'jake'}, final_: true);
      final e = EventSkins.from([EventRound(number: 1, tracker: r1)]);
      expect(e.series.keys.toSet(), {'jake', 'kim'});
    });
  });
}
