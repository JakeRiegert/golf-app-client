import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/cup_model.dart';

Map<String, dynamic> doc({String state = 'open', String? leader, num? pool = 12, List<Map<String, dynamic>>? rounds, List<Map<String, dynamic>>? teams}) => {
      'enabled': true,
      'pool': pool,
      'teams': teams ??
          [
            {'teamId': 'a', 'name': 'Pine', 'color': '#3DD6A3', 'points': 5.5, 'projected': 6, 'remaining': 3},
            {'teamId': 'b', 'name': 'Straw', 'color': '#F0C94A', 'points': 3, 'projected': 3.5, 'remaining': 3},
          ],
      'rounds': rounds ??
          [
            {'roundId': 'r1', 'number': 1, 'name': 'Best ball day', 'status': 'finalized', 'source': 'match', 'pool': 4, 'totals': {'a': {'points': 3, 'projected': 3, 'remaining': 0}, 'b': {'points': 1, 'projected': 1, 'remaining': 0}}},
            {'roundId': 'r2', 'number': 2, 'status': 'live', 'source': 'aggregate', 'pool': 4, 'totals': {}},
            {'roundId': 'r3', 'number': 3, 'status': 'scheduled', 'source': 'match', 'pool': null, 'totals': {}},
          ],
      'cup': {'state': state, 'leaderTeamId': leader},
    };

Map<String, dynamic> day(int n, String status) => {'roundId': 'r$n', 'number': n, 'status': status, 'source': 'match', 'pool': status == 'scheduled' ? null : 4, 'totals': {}};

void main() {
  potTests();
  test('off when the competition is off or missing', () {
    expect(CupView.from(null).enabled, isFalse);
    expect(CupView.from({'enabled': false}).enabled, isFalse);
  });

  test('reads teams, days and the pool', () {
    final v = CupView.from(doc());
    expect(v.twoTeams, isTrue);
    expect(v.days.map((d) => d.stage), [DayStage.done, DayStage.live, DayStage.toPlay]);
    expect(v.days.first.totalsOf('a').points, 3);
    expect(v.days.first.totalsOf('zzz').points, 0);
    expect(v.days.first.title, 'Day 1 \u00B7 Best ball day');
    expect(v.days[1].title, 'Day 2');
    expect(v.pool, 12);
  });

  test('status word follows the days', () {
    expect(CupView.from(doc()).status, 'LIVE');
    expect(CupView.from(doc(rounds: [day(1, 'finalized'), day(2, 'scheduled')])).status, 'AFTER 1 OF 2');
    expect(CupView.from(doc(rounds: [day(1, 'finalized')])).status, 'FINAL');
    expect(CupView.from(doc(rounds: [day(1, 'scheduled')])).status, 'NOT STARTED');
  });

  test('an ended round awaiting the final say counts as played', () {
    final v = CupView.from(doc(rounds: [day(1, 'pending_review'), day(2, 'live')]));
    expect(v.days.map((d) => d.stage), [DayStage.done, DayStage.live]);
    expect(CupView.from(doc(rounds: [day(1, 'finalized'), day(2, 'pending_review')])).status, 'FINAL');
  });

  test('clinch is more than half the pool, two teams only', () {
    expect(CupView.from(doc()).clinch, 6.5);
    expect(CupView.from(doc(pool: 11)).clinch, 6);
    final three = CupView.from(doc(teams: [
      {'teamId': 'a', 'name': 'A', 'points': 1},
      {'teamId': 'b', 'name': 'B', 'points': 1},
      {'teamId': 'c', 'name': 'C', 'points': 1},
    ]));
    expect(three.clinch, isNull);
    expect(three.poolLine, '12 points in the cup');
    expect(CupView.from(doc()).poolLine, '12 points in the cup \u00B7 6\u00BD clinches');
  });

  test('headline is one short line', () {
    expect(CupView.from(doc()).headline, 'Pine leads');
    expect(CupView.from(doc(state: 'dormant', leader: 'a')).headline, 'Dormy');
    expect(CupView.from(doc(state: 'won', leader: 'a')).headline, 'Pine wins');
    expect(CupView.from(doc(state: 'tied')).headline, 'All square');
    final level = CupView.from(doc(teams: [
      {'teamId': 'a', 'name': 'Pine', 'points': 2},
      {'teamId': 'b', 'name': 'Straw', 'points': 2},
    ]));
    expect(level.headline, 'All square');
    final straw = CupView.from(doc(teams: [
      {'teamId': 'a', 'name': 'Pine', 'points': 1},
      {'teamId': 'b', 'name': 'Straw', 'points': 2},
    ]));
    expect(straw.headline, 'Straw leads');
  });

  test('three teams: the one in front leads', () {
    final v = CupView.from(doc(teams: [
      {'teamId': 'a', 'name': 'A', 'points': 4},
      {'teamId': 'b', 'name': 'B', 'points': 3},
      {'teamId': 'c', 'name': 'C', 'points': 1},
    ]));
    expect(v.headline, 'A leads');
  });

  test('a pool still unknown gives no clinch line', () {
    final v = CupView.from(doc(pool: null));
    expect(v.poolLine, isNull);
    expect(v.clinch, isNull);
  });

  test('text helpers', () {
    expect(pairText(5.5, 2.5), '5\u00BD \u2013 2\u00BD');
    expect(dollarsText(16000), '\$160');
    expect(dollarsText(1250), '\$12.50');
  });
}

void potTests() {
  test('pot status words', () {
    expect(potStatus(isFinal: true, pending: false, cupWon: true, places: 1), 'FINAL');
    expect(potStatus(isFinal: false, pending: true, cupWon: false, places: 1), 'TIEBREAK');
    expect(potStatus(isFinal: false, pending: false, cupWon: true, places: 1), 'CLINCHED');
    expect(potStatus(isFinal: false, pending: false, cupWon: true, places: 2), 'LIVE');
    expect(potStatus(isFinal: false, pending: false, cupWon: false, places: 1), 'LIVE');
  });

  group('a day on a cup document written before it carried the day points', () {
    test('teamTotalsFrom reads a round\'s totals map and ignores junk', () {
      final t = teamTotalsFrom({'p': {'points': 3.5, 'projected': 3.5, 'remaining': 0}, 's': {'points': 2.5}, 'x': 'no'});
      expect(t.keys.toSet(), {'p', 's'});
      expect(t['p']!.points, 3.5);
      expect(t['s']!.projected, 0);
      expect(teamTotalsFrom(null), isEmpty);
    });

    test('withTotals fills the day in and keeps everything else', () {
      const day = CupDay(roundId: 'r1', number: 1, name: 'Day', stage: DayStage.done, source: 'match', pool: 6, totals: {});
      final filled = day.withTotals(teamTotalsFrom({'p': {'points': 4, 'projected': 4, 'remaining': 0}}));
      expect(filled.totalsOf('p').points, 4);
      expect(filled.roundId, 'r1');
      expect(filled.stage, DayStage.done);
      expect(day.totalsOf('p').points, 0);
    });
  });
}
