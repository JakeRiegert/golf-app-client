import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/scoring_helpers.dart';
import 'package:golf_app_client/stableford_card_model.dart';
import 'package:golf_app_client/stableford_model.dart';

Map<String, dynamic> roundWith(Map<String, dynamic> config) => {
  'formats': [
    {'formatId': 'stableford', 'config': config},
  ],
};

ScoreRow score(String id, int hole, int strokes, {String kind = 'played'}) => ScoreRow(playerId: id, hole: hole, strokes: strokes, kind: kind, clientTime: hole);

StablefordEntry entry(String id, {int points = 0, int handicap = 0, int? total, int? rank, bool tied = false, int thru = 0}) => StablefordEntry(
  playerId: id, thru: thru, points: points, handicap: handicap, total: total, rank: rank, tied: tied, incomplete: false, needsHandicap: false, withdrawn: false,
);

void main() {
  final club = stablefordSetupOf(roundWith({
    'points': {'worse': 0, 'bogey': 2, 'par': 3, 'birdie': 5, 'eagle': 8, 'albatross': 11},
    'scoring': 'gross',
    'addHandicap': true,
    'highHandicap': {'min': 19, 'doubleBogeyPoints': 1},
  }))!;

  test('the club table is the default and the guide lists every score', () {
    final g = stablefordGuide(club);
    expect(g.map((x) => x.points), [11, 8, 5, 3, 2, 0, 0]);
    expect(g.first.label, contains('Double eagle'));
    expect(stablefordGuideNotes(club).join(' '), allOf(contains('19'), isNot(contains('added'))));
  });

  test('points follow the table, pickups score the worst, and the high rule makes a holed-out double bogey worth 1', () {
    final sheets = buildStablefordSheets(
      setup: club,
      holes: [1, 2, 3, 4, 5],
      parOf: (_) => 4,
      strokeIndexOf: (h) => h,
      yardsOf: (_) => 380,
      playingHandicaps: const {},
      latest: {
        'a': {1: score('a', 1, 3), 2: score('a', 2, 4), 3: score('a', 3, 5), 4: score('a', 4, 6), 5: score('a', 5, 9, kind: 'pickup')},
        'b': {4: score('b', 4, 6)},
      },
      entries: [entry('a', handicap: 8), entry('b', handicap: 22)],
    );
    final a = sheets[0].holes.map((h) => h.points).toList();
    expect(a, [5, 3, 2, 0, 0]);
    expect(sheets[0].holes.map((h) => h.word).toList(), ['BIRDIE', 'PAR', 'BOGEY', 'DOUBLE BOGEY', 'PICKUP']);
    // Handicap 22 is over the 19 line: the same double bogey is worth 1.
    expect(sheets[1].holes[3].points, 1);
    expect(sheets[1].holes[0].points, isNull);
    expect(sheets[0].out, 10);
    expect(sheets[0].inn, 0);
    expect(sheets[0].holes.first.yards, 380);
  });

  test('a net table takes the handicap strokes off the hardest holes', () {
    final net = stablefordSetupOf(roundWith({'preset': 'standard', 'scoring': 'net', 'addHandicap': false, 'points': {'worse': 0, 'bogey': 1, 'par': 2, 'birdie': 3, 'eagle': 4, 'albatross': 5}, 'highHandicap': null}))!;
    expect(net.net, isTrue);
    final sheets = buildStablefordSheets(
      setup: net,
      holes: [1, 2],
      parOf: (_) => 4,
      strokeIndexOf: (h) => h == 1 ? 2 : 1,
      yardsOf: (_) => null,
      playingHandicaps: const {'a': 1},
      latest: {
        'a': {1: score('a', 1, 5), 2: score('a', 2, 5)},
      },
      entries: [entry('a')],
    );
    // Hole 2 is the hardest (index 1): the stroke goes there, so a 5 is a net par (2 points). Hole 1 stays a bogey (1).
    expect(sheets.single.holes.map((h) => h.points).toList(), [1, 2]);
    expect(sheets.single.holes[1].strokes, 1);
  });

  test('on a back nine round OUT and IN split at nine holes', () {
    final sheets = buildStablefordSheets(
      setup: club,
      holes: [for (var h = 1; h <= 18; h++) h],
      parOf: (_) => 4,
      strokeIndexOf: (h) => h,
      yardsOf: (_) => null,
      playingHandicaps: const {},
      latest: {
        'a': {for (var h = 1; h <= 18; h++) h: score('a', h, 4)},
      },
      entries: [entry('a')],
    );
    expect(sheets.single.out, 27);
    expect(sheets.single.inn, 27);
    expect(sheets.single.holePointsTotal, 54);
  });

  test('yardage comes from the default tee, then the first tee, then the holes themselves', () {
    final round = {
      'defaultTeeId': 'w',
      'course': {
        'tees': [
          {'id': 'b', 'name': 'Blue', 'yards': [400, 500]},
          {'id': 'w', 'name': 'White', 'yards': [350, 450]},
        ],
      },
    };
    expect(roundYards(round), [350, 450]);
    expect(roundTeeName(round), 'White');
    expect(roundYards({'course': {'tees': [{'id': 'b', 'name': 'Blue', 'yards': [400, null]}]}}), [400, null]);
    expect(roundYards({'course': {'holes': [{'yards': 300}, {'par': 4}]}}), [300, null]);
    expect(roundYards({}), isEmpty);
  });

  test('the folded card shows the top four and me, with how far I am behind', () {
    Map<String, dynamic> row(String id, int points, int handicap, int rank, {bool tied = false, int thru = 12}) => {
      'playerId': id, 'thru': thru, 'points': points, 'handicap': handicap, 'total': points + handicap, 'rank': rank, 'tied': tied,
    };
    final standings = {
      'ended': false,
      'rows': [row('k', 40, 18, 1), row('p', 38, 18, 2), row('s', 30, 10, 3, tied: true), row('d', 28, 12, 3, tied: true), row('me', 25, 14, 5), row('z', 20, 5, 6)],
    };
    final s = StablefordSummary.from(standings, 'me', club);
    expect(s.bars.map((b) => b.playerId), ['k', 'p', 's', 'd', 'me']);
    expect(s.more, 1);
    expect(s.behind, 19);
    expect(s.bars.first.fraction, 1.0);
    expect(s.bars.last.isMe, isTrue);
    expect(s.thru, 12);
    expect(ordinalPos(2, false), '2nd');
    expect(ordinalPos(3, true), 'T3');
    expect(ordinalPos(11, false), '11th');
    expect(ordinalPos(22, false), '22nd');
  });

  test('with no points yet the card is empty', () {
    expect(StablefordSummary.from(null, 'me', club).isEmpty, isTrue);
    expect(StablefordSummary.from({'rows': <Object>[]}, 'me', club).isEmpty, isTrue);
  });

  test('tones: birdie and better gold, par green, the worst dim', () {
    expect(pointsTone(club, 5), PointsTone.great);
    expect(pointsTone(club, 8), PointsTone.great);
    expect(pointsTone(club, 3), PointsTone.par);
    expect(pointsTone(club, 2), PointsTone.normal);
    expect(pointsTone(club, 0), PointsTone.dim);
  });

  group('the Total tab\'s gross and net views', () {
    StablefordEntry e(String id, int points, int handicap, {int thru = 18, int? rank, bool tied = false}) => StablefordEntry(
      playerId: id, thru: thru, points: points, handicap: handicap, total: thru == 0 ? null : points + handicap, rank: rank, tied: tied, incomplete: false, needsHandicap: false, withdrawn: false);

    test('only a round that adds the handicap has a net view', () {
      expect(stablefordHasNet(club), isTrue);
    });

    test('net keeps the server order, gross puts the most points first and places by points', () {
      final entries = [e('a', 30, 20, rank: 1), e('b', 35, 10, rank: 2), e('c', 35, 8, rank: 3), e('d', 0, 5, thru: 0)];
      expect(stablefordOrdered(entries, gross: false).map((x) => x.playerId), ['a', 'b', 'c', 'd']);
      expect(stablefordOrdered(entries, gross: true).map((x) => x.playerId), ['b', 'c', 'a', 'd']);
      expect(stablefordGrossPositions(entries), {'a': '3', 'b': 'T1', 'c': 'T1', 'd': '-'});
    });

    test('the number shown is the server total for net and the points for gross', () {
      final x = e('a', 17, 21);
      expect(stablefordValue(x, net: true), '38');
      expect(stablefordValue(x, net: false), '17');
    });
  });
}
