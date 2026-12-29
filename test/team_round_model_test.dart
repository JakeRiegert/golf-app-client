import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/match_model.dart';
import 'package:golf_app_client/team_round_model.dart';

const setup = MatchSetup(enabled: true, net: false, three: false, front: 1, back: 1, total: 1);

Map<String, dynamic> hole(int n, {bool complete = true, int? winner}) => {'hole': n, 'complete': complete, 'winner': winner, 'conceded': null};

Map<String, dynamic> seg(String state, {int thru = 0, int lead = 0, int? leader, String? margin, List<num>? points}) => {
      'key': 'total',
      'state': state,
      'thru': thru,
      'lead': lead,
      'leader': leader,
      'margin': margin,
      'dormie': false,
      'points': points,
      'decision': null,
      'holes': List.generate(18, (i) => i + 1),
    };

// A match document entry: [a] plays [b]; [played] holes done.
Map<String, dynamic> matchDoc(String id, String a, String b, Map<String, dynamic> segment, {int played = 18, int order = 1}) => {
      'matchId': id,
      'groupId': 'g$order',
      'groupOrder': order,
      'blocked': null,
      'sides': [
        {'playerIds': [a]},
        {'playerIds': [b]},
      ],
      'result': {
        'holes': [for (var h = 1; h <= 18; h++) hole(h, complete: h <= played)],
        'segments': [segment],
        'points': segment['points'] ?? [0, 0],
      },
    };

Map<String, dynamic> line(String id, int order, List<String> teams, {List<num> points = const [0, 0], List<num> projected = const [0, 0], num unsettled = 0}) =>
    {'groupId': 'g$order', 'matchId': id, 'teams': teams, 'problem': null, 'points': points, 'projected': projected, 'unsettled': unsettled, 'settled': []};

void main() {
  group('a match round', () {
    final teamsDoc = {
      'ended': false,
      'source': 'match',
      'totals': {
        'pine': {'points': 1.5, 'projected': 2.5, 'remaining': 1},
        'straw': {'points': 0.5, 'projected': 1.5, 'remaining': 1},
      },
      'matches': [
        line('m1', 1, ['pine', 'straw'], points: [1, 0], projected: [1, 0]),
        line('m2', 2, ['pine', 'straw'], points: [0.5, 0.5], projected: [0.5, 0.5]),
        line('m3', 3, ['pine', 'straw'], projected: [1, 0], unsettled: 1),
      ],
      'playersInMatches': {'pine': 3, 'straw': 3},
    };
    final matchDocs = {
      'matches': [
        matchDoc('m1', 'jake', 'dana', seg('won', thru: 14, lead: 5, leader: 0, margin: '5&4', points: [1, 0]), order: 1),
        matchDoc('m2', 'kim', 'max', seg('halved', thru: 18, points: [0.5, 0.5]), order: 2),
        matchDoc('m3', 'pat', 'lee', seg('inProgress', thru: 12, lead: 2, leader: 0), played: 12, order: 3),
      ],
    };
    final view = TeamRoundView.from(teamsDoc, matchDocs, setup);

    test('reads totals and says when something is still moving', () {
      expect(view.totalsOf('pine').points, 1.5);
      expect(view.totalsOf('straw').projected, 1.5);
      expect(view.moving, isTrue);
      expect(projectedText(view, ['pine', 'straw']), '2\u00BD \u2013 1\u00BD');
    });

    test('has no projection once the round has ended or nothing moves', () {
      final ended = TeamRoundView.from({...teamsDoc, 'ended': true}, matchDocs, setup);
      expect(projectedText(ended, ['pine', 'straw']), isNull);
    });

    test('puts each match in its stage', () {
      expect(view.matches.map((m) => m.stage).toList(), [MatchStage.done, MatchStage.done, MatchStage.live]);
    });

    test('the leader of a finished match is who got the point, of a live one who is ahead, null when level', () {
      expect(view.matches[0].leaderSide, 0);
      expect(view.matches[1].leaderSide, isNull);
      expect(view.matches[2].leaderSide, 0);
    });

    test('a match with no holes played yet is to play', () {
      final fresh = TeamRoundView.from(
        {
          ...teamsDoc,
          'matches': [line('m4', 4, ['pine', 'straw'], unsettled: 1)],
        },
        {
          'matches': [matchDoc('m4', 'a', 'b', seg('notStarted'), played: 0, order: 4)],
        },
        setup,
      );
      expect(fresh.matches.single.stage, MatchStage.toPlay);
    });

    test('puts your match first and keeps the rest in order', () {
      final order = view.matchesMineFirst('lee').map((m) => m.matchId).toList();
      expect(order, ['m3', 'm1', 'm2']);
    });

    test('lists every player a line names once', () {
      expect(view.playerIds, {'jake', 'dana', 'kim', 'max', 'pat', 'lee'});
    });

    test('a match that cannot count keeps its reason and no summary join is needed', () {
      final bad = TeamRoundView.from(
        {
          ...teamsDoc,
          'matches': [
            {'groupId': 'g1', 'matchId': 'mx', 'teams': null, 'problem': 'sameTeam', 'points': [0, 0], 'projected': [0, 0], 'unsettled': 0, 'settled': []},
          ],
        },
        matchDocs,
        setup,
      );
      expect(bad.matches.single.teamIds, isNull);
      expect(bad.matches.single.problem, 'sameTeam');
    });
  });

  group('a round counted by score', () {
    Map<String, dynamic> team(String id, num? total, List<(String, num)> counted, {int missing = 0}) => {
          'teamId': id,
          'total': total,
          'counted': [for (final c in counted) {'playerId': c.$1, 'toPar': c.$2}],
          'missing': missing,
        };
    final doc = {
      'ended': true,
      'source': 'aggregate',
      'totals': {
        'pine': {'points': 3, 'projected': 3, 'remaining': 0},
        'straw': {'points': 1, 'projected': 1, 'remaining': 0},
      },
      'matches': [],
      'aggregate': {
        'count': 2,
        'scoring': 'net',
        'format': 'strokePlay',
        'places': [3, 1],
        'fill': 4,
        'higherIsBetter': false,
        'missingFormat': false,
        'noHandicap': ['zed'],
        'teams': [
          team('straw', 1, [('max', 0), ('ola', 1)], missing: 1),
          team('pine', -7, [('jake', -4), ('kim', -3)]),
        ],
      },
    };
    final view = TeamRoundView.from(doc, null, setup);
    final agg = view.aggregate!;

    test('ranks the teams best first with the points they get', () {
      expect(agg.teams.map((t) => t.teamId).toList(), ['pine', 'straw']);
      expect(agg.teams.map((t) => t.rank).toList(), [1, 2]);
      expect(agg.teams.map((t) => t.points).toList(), [3, 1]);
    });

    test('a tie shares the place', () {
      final tied = TeamRoundView.from(
        {
          ...doc,
          'aggregate': {
            ...(doc['aggregate'] as Map<String, dynamic>),
            'teams': [team('a', 2, []), team('b', 2, []), team('c', 5, [])],
          },
        },
        null,
        setup,
      ).aggregate!;
      expect(tied.teams.map((t) => t.rank).toList(), [1, 1, 3]);
    });

    test('Stableford counts the highest total as best', () {
      final st = TeamRoundView.from(
        {
          ...doc,
          'aggregate': {
            ...(doc['aggregate'] as Map<String, dynamic>),
            'format': 'stableford',
            'teams': [team('a', 60, []), team('b', 72, [])],
          },
        },
        null,
        setup,
      ).aggregate!;
      expect(st.teams.first.teamId, 'b');
    });

    test('says the setup in a few words', () {
      expect(aggregateHeadline(agg), 'Best 2 net \u00B7 1st 3, 2nd 1');
    });

    test('shows to par for strokes and a plain number for Stableford', () {
      expect(aggregateScoreText(-7, stableford: false), '\u22127');
      expect(aggregateScoreText(0, stableford: false), 'E');
      expect(aggregateScoreText(2, stableford: false), '+2');
      expect(aggregateScoreText(72, stableford: true), '72');
      expect(aggregateScoreText(null, stableford: false), '\u2013');
    });

    test('counts what is missing', () {
      expect(agg.noHandicap, 1);
      expect(agg.teams.last.missing, 1);
      expect(agg.fill, 4);
    });
  });
}
