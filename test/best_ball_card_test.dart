import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/best_ball_card_model.dart';
import 'package:golf_app_client/best_ball_model.dart';

SideSheet sheet({required Map<String, Map<int, CardBall>> cards, required int count, required bool net, Map<String, int> playing = const {}, List<String> members = const ['a', 'b'], List<int>? holes}) => buildSideSheet(
  members: members,
  holes: holes ?? [1, 2, 3],
  parOf: (_) => 4,
  strokeIndexOf: (h) => h,
  yardsOf: (h) => 300 + h,
  playing: playing,
  cards: cards,
  count: count,
  net: net,
);

void main() {
  test('the better ball counts, the side total adds up, and a hole waits until everyone has scored', () {
    final s = sheet(
      cards: {
        'a': {1: const CardBall(5), 2: const CardBall(4), 3: const CardBall(3)},
        'b': {1: const CardBall(4), 2: const CardBall(6)},
      },
      count: 1,
      net: false,
    );
    expect(s.holes[0].balls.map((b) => b!.counted), [false, true]);
    expect(s.holes[0].toPar, 0);
    expect(s.holes[1].balls.map((b) => b!.counted), [true, false]);
    expect(s.holes[1].running, 0);
    // Hole 3: only a has scored, so it does not count yet.
    expect(s.holes[2].complete, isFalse);
    expect(s.holes[2].toPar, isNull);
    expect(s.holes[2].balls[0]!.counted, isFalse);
    expect(s.thru, 2);
    expect(s.holes[0].yards, 301);
  });

  test('two balls tied for the counting place are both counted, but the side only adds one', () {
    final s = sheet(cards: {'a': {1: const CardBall(3)}, 'b': {1: const CardBall(3)}}, count: 1, net: false, holes: [1]);
    expect(s.holes[0].balls.map((b) => b!.counted), [true, true]);
    expect(s.holes[0].toPar, -1);
  });

  test('a pickup loses a tie to a real score and shows as a pickup', () {
    final s = sheet(cards: {'a': {1: const CardBall(8, pickup: true)}, 'b': {1: const CardBall(8)}}, count: 1, net: false, holes: [1]);
    expect(s.holes[0].balls.map((b) => b!.counted), [false, true]);
    expect(s.holes[0].balls[0]!.pickup, isTrue);
  });

  test('net takes each player\'s strokes off the hardest holes, and counts by net', () {
    // a receives 1 stroke (on hole 1, stroke index 1). gross a=5, b=5 on hole 1: net a=4 wins.
    final s = sheet(
      cards: {'a': {1: const CardBall(5), 2: const CardBall(5)}, 'b': {1: const CardBall(5), 2: const CardBall(5)}},
      count: 1,
      net: true,
      playing: {'a': 1, 'b': 0},
      holes: [1, 2],
    );
    expect(s.holes[0].balls[0]!.net, 4);
    expect(s.holes[0].balls[0]!.received, 1);
    expect(s.holes[0].balls.map((b) => b!.counted), [true, false]);
    expect(s.holes[0].toPar, 0);
    expect(s.holes[1].toPar, 1);
    expect(s.toPar, 1);
    expect(s.holes[1].running, 1);
  });

  test('two balls count: the best two of three are added', () {
    final s = sheet(
      members: ['a', 'b', 'c'],
      cards: {'a': {1: const CardBall(3)}, 'b': {1: const CardBall(5)}, 'c': {1: const CardBall(4)}},
      count: 2,
      net: false,
      holes: [1],
    );
    expect(s.holes[0].balls.map((b) => b!.counted), [true, false, true]);
    expect(s.holes[0].toPar, -1 + 0);
    expect(s.countedBy(0), 1);
    expect(s.countedBy(1), 0);
  });

  test('OUT and IN split at nine holes', () {
    final cards = {
      'a': {for (var h = 1; h <= 18; h++) h: CardBall(h <= 9 ? 3 : 5)},
      'b': {for (var h = 1; h <= 18; h++) h: const CardBall(6)},
    };
    final s = sheet(cards: cards, count: 1, net: false, holes: [for (var h = 1; h <= 18; h++) h]);
    expect(s.outToPar(), -9);
    expect(s.inToPar(), 9);
    expect(s.toPar, 0);
    expect(s.memberSum(0, front: true), 27);
    expect(s.memberSum(0, front: false), 45);
  });

  test('card documents and the playing map are read', () {
    expect(cardBalls({'holes': {'3': {'strokes': 5, 'kind': 'pickup'}, '4': {'strokes': 4, 'kind': 'played'}, 'x': 1}}).keys, [3, 4]);
    expect(cardBalls({'holes': {'3': {'strokes': 5, 'kind': 'pickup'}}})[3]!.pickup, isTrue);
    expect(bestBallPlaying({'playing': {'a': 3}}), {'a': 3});
    expect(bestBallPlaying({'rows': []}), isNull);
  });

  test('standing lines and group filtering', () {
    BestBallEntry e(String id, String g, int toPar, int rank, List<String> ids) =>
        BestBallEntry(sideId: id, groupId: g, playerIds: ids, thru: 3, gross: null, net: BestBallView(total: 0, toPar: toPar, rank: rank, tied: false));
    final list = [e('s1', 'g1', -4, 1, ['a', 'b']), e('s2', 'g2', -2, 2, ['c', 'd']), e('s3', 'g1', 1, 3, ['e', 'f'])];
    String title(BestBallEntry x) => x.playerIds.join('&');
    expect(standingLine(list[0], list, true, title), 'Leading by 2');
    expect(standingLine(list[1], list, true, title), '2 behind a&b');
    expect(filterByGroup(list, 'g1').map((x) => x.sideId), ['s1', 's3']);
    expect(filterByGroup(list, null).length, 3);
    expect(sideOf(list, 'd')!.sideId, 's2');
    expect(sideOf(list, 'z'), isNull);
  });
}
