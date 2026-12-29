import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/match_card_model.dart';
import 'package:golf_app_client/match_model.dart';
import 'package:golf_app_client/round_mode/match_card.dart';
import 'package:golf_app_client/round_mode/rm_theme.dart';

MatchSetup setup({bool three = false}) => MatchSetup(enabled: true, net: true, three: three, front: 1, back: 1, total: 1);

Map<String, dynamic> hole(int n, {bool complete = true, int? winner, int? conceded}) => {'hole': n, 'complete': complete, 'winner': winner, 'conceded': conceded};

Map<String, dynamic> match(List<Map<String, dynamic>> segments, {List<num> points = const [0, 0], int played = 9, String? blocked}) => {
      'matchId': 'm1',
      'groupId': 'g1',
      'groupOrder': 1,
      'blocked': blocked,
      'sides': [
        {'playerIds': ['jake', 'sam']},
        {'playerIds': ['kim']},
      ],
      'result': {
        'holes': [for (var h = 1; h <= 18; h++) hole(h, complete: h <= played, winner: h <= played && h % 3 == 0 ? 0 : (h <= played && h % 3 == 1 ? 1 : null))],
        'segments': segments,
        'points': points,
        'strokes': {'kim': 2},
      },
    };

Map<String, dynamic> seg(String key, String state, {int thru = 0, int lead = 0, int? leader, String? margin, bool dormie = false, List<num>? points, Object? decision}) =>
    {'key': key, 'state': state, 'thru': thru, 'lead': lead, 'leader': leader, 'margin': margin, 'dormie': dormie, 'points': points, 'decision': decision, 'holes': List.generate(18, (i) => i + 1)};

void main() {
  group('match summary', () {
    test('one-point match in progress shows holes up in the middle and a dash for points', () {
      final s = MatchSummary.from(match([seg('total', 'inProgress', thru: 9, lead: 2, leader: 0)]), setup());
      expect(s.middle, '2 UP');
      expect(s.sub, 'thru 9');
      expect(s.settled, isFalse);
      expect(s.leader, 0);
      expect(s.live, isTrue);
      expect(s.sideOf('kim'), 1);
    });

    test('all square and dormie', () {
      final a = MatchSummary.from(match([seg('total', 'inProgress', thru: 5)]), setup());
      expect(a.middle, 'A/S');
      final d = MatchSummary.from(match([seg('total', 'inProgress', thru: 16, lead: 2, leader: 1, dormie: true)]), setup());
      expect(d.middle, '2 UP');
      expect(d.sub, 'thru 16 \u00B7 dormie');
    });

    test('three-part match names the part being played and shows settled points', () {
      final s = MatchSummary.from(
        match([seg('front', 'won', thru: 9, lead: 3, leader: 0, margin: '3&2', points: [1, 0]), seg('back', 'inProgress', thru: 3, lead: 1, leader: 1), seg('total', 'inProgress', thru: 12, lead: 1, leader: 0)], points: [1, 0], played: 12),
        setup(three: true),
      );
      expect(s.middle, '1 UP');
      expect(s.sub, 'Back 9 \u00B7 thru 3');
      expect(s.settled, isTrue);
      expect(s.points, [1, 0]);
    });

    test('a finished three-part match says Final', () {
      final s = MatchSummary.from(
        match([seg('front', 'won', margin: '2 UP', leader: 0, points: [1, 0]), seg('back', 'halved', points: [0.5, 0.5]), seg('total', 'won', margin: '1 UP', leader: 0, points: [1, 0])], points: [2.5, 0.5], played: 18),
        setup(three: true),
      );
      expect(s.middle, 'Final');
      expect(s.leader, 0);
      expect(s.live, isFalse);
    });

    test('an unfinished part waits for a decision', () {
      final s = MatchSummary.from(match([seg('total', 'unfinished', thru: 14, lead: 1, leader: 0)], played: 14), setup());
      expect(s.middle, 'Undecided');
    });

    test('an unfinished part says what the organizer decided', () {
      MatchSummary of(Object? decision, List<num> points) =>
          MatchSummary.from(match([seg('total', 'unfinished', thru: 8, lead: 1, leader: 0, decision: decision, points: points)], played: 8), setup());
      final split = of('halve', [0.5, 0.5]);
      expect(split.middle, 'Split');
      expect(split.sub, 'after 8');
      expect(split.leader, isNull);
      final leader = of('leader', [1, 0]);
      expect(leader.middle, '1 UP');
      expect(leader.sub, 'after 8 \u00B7 point to the leader');
      expect(leader.leader, 0);
      expect(of('drop', [0, 0]).middle, 'Dropped');
    });

    test('a blocked match says it is not scored', () {
      final s = MatchSummary.from(match(const [], blocked: 'noCourse'), setup());
      expect(s.middle, 'Not scored');
    });

    test('holes carry the winner and halves', () {
      final s = MatchSummary.from(match([seg('total', 'inProgress', thru: 9)]), setup());
      expect(s.holes.length, 18);
      expect(s.holes[2].winner, 0); // hole 3
      expect(s.holes[0].winner, 1); // hole 1
      expect(s.holes[1].halved, isTrue);
      expect(s.holes[10].complete, isFalse);
    });

    test('your match comes first', () {
      final other = {'matchId': 'x', 'sides': [{'playerIds': ['a']}, {'playerIds': ['b']}]};
      final mine = {'matchId': 'y', 'sides': [{'playerIds': ['jake']}, {'playerIds': ['c']}]};
      expect(matchesMineFirst([other, mine, other], 'jake').map((m) => m['matchId']), ['y', 'x', 'x']);
    });
  });

  testWidgets('the detail card draws at phone width with every button', (tester) async {
    tester.view.physicalSize = const Size(375, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var conceded = false;
    final m = match([seg('front', 'won', thru: 9, lead: 3, leader: 0, margin: '3&2', points: [1, 0]), seg('back', 'unfinished', thru: 6, lead: 1, leader: 1), seg('total', 'inProgress', thru: 15, lead: 1, leader: 0)], points: [1, 0], played: 15);
    (m['result'] as Map)['holes'] = [for (var h = 1; h <= 18; h++) hole(h, complete: h <= 15, winner: h % 3 == 0 && h <= 15 ? 0 : null, conceded: h == 3 ? 1 : null)];
    final summary = MatchSummary.from(m, setup(three: true));
    await tester.pumpWidget(MaterialApp(
      theme: roundModeTheme(),
      home: Scaffold(
        body: ListView(children: [
          MatchDetailCard(
            summary: summary,
            match: m,
            setup: setup(three: true),
            uid: 'jake',
            name: (id) => id == 'jake' ? 'You' : id[0].toUpperCase() + id.substring(1),
            canConcede: true,
            canDecide: true,
            busy: false,
            onConcede: () => conceded = true,
            onUndo: (_) {},
            onDecide: (_) {},
          ),
        ]),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.text('You & Sam'), findsWidgets);
    expect(find.text('Concede a hole'), findsOneWidget);
    expect(find.text('Decide what it is worth'), findsOneWidget);
    expect(find.text('Take back'), findsOneWidget);
    await tester.tap(find.text('Concede a hole'));
    expect(conceded, isTrue);
  });

  testWidgets('the folded row draws with its strip', (tester) async {
    tester.view.physicalSize = const Size(375, 300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final summary = MatchSummary.from(match([seg('total', 'inProgress', thru: 9, lead: 2, leader: 0)]), setup());
    await tester.pumpWidget(MaterialApp(theme: roundModeTheme(), home: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: MatchMiniCard(summary: summary, uid: 'jake', name: (id) => id)))));
    expect(tester.takeException(), isNull);
    expect(find.text('2 UP'), findsOneWidget);
  });
}
