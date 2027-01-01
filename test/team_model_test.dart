import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/team_model.dart';

Map<String, dynamic> doc(List<List<Object>> teams, {bool provisional = true, bool tied = false}) => {
  'enabled': true,
  'provisional': provisional,
  'tied': tied,
  'teams': [for (final t in teams) {'teamId': t[0], 'name': t[0], 'color': null, 'points': t[1], 'projected': t[2], 'remaining': t[3]}],
};

void main() {
  aggregateFormatTests();
  cupTests();
  potTests();
  group('the scoreboard', () {
    test('is off without a document, or when switched off', () {
      expect(teamBoardOf(null).enabled, false);
      expect(teamBoardOf({'enabled': false, 'teams': []}).enabled, false);
    });
    test('reads the teams in the order the server gave', () {
      final b = teamBoardOf(doc([['Aces', 7.5, 8, 3], ['Birdies', 4.5, 5, 3]]));
      expect(b.rows.map((r) => r.name), ['Aces', 'Birdies']);
      expect(b.rows.first.points, 7.5);
    });
    test('says who leads, for two teams', () {
      expect(standingLine(teamBoardOf(doc([['Aces', 7.5, 8, 3], ['Birdies', 4.5, 5, 3]]))), 'Aces lead 7½ to 4½');
      expect(standingLine(teamBoardOf(doc([['Aces', 7.5, 8, 0], ['Birdies', 4.5, 4.5, 0]], provisional: false))), 'Aces won 7½ to 4½');
      expect(standingLine(teamBoardOf(doc([['Aces', 6, 6, 0], ['Birdies', 6, 6, 0]], tied: true))), 'Tied at 6');
      expect(standingLine(teamBoardOf(doc([['Aces', 0, 0, 4], ['Birdies', 0, 0, 4]]))), 'No points yet.');
    });
    test('lists every team for three or more', () {
      expect(standingLine(teamBoardOf(doc([['Aces', 5, 5, 0], ['Birdies', 3, 3, 0], ['Cobras', 1.5, 1.5, 0]]))), 'Aces 5, Birdies 3, Cobras 1½');
      expect(standingLine(teamBoardOf(doc([['Aces', 5, 5, 0], ['Birdies', 5, 5, 0], ['Cobras', 1, 1, 0]], tied: true))), 'Tied for the lead: Aces 5, Birdies 5, Cobras 1');
    });
    test('says how much is left to play', () {
      expect(toPlayLine(teamBoardOf(doc([['Aces', 1, 1, 7], ['Birdies', 0, 0, 7]]))), '7 points still to play');
      expect(toPlayLine(teamBoardOf(doc([['Aces', 1, 1, 1], ['Birdies', 0, 0, 1]]))), '1 point still to play');
      expect(toPlayLine(teamBoardOf(doc([['Aces', 1, 1, 0], ['Birdies', 0, 0, 0]]))), isNull);
    });
    test('notes where a team is heading', () {
      final b = teamBoardOf(doc([['Aces', 1, 2.5, 1]]));
      expect(projectedNote(b.rows.first), ' (heading for 2½)');
      expect(projectedNote(teamBoardOf(doc([['Aces', 1, 1, 0]])).rows.first), '');
    });
  });

  group('a round', () {
    test('counts its matches when match play is on, unless told otherwise', () {
      expect(sourceOf({}), 'none');
      expect(sourceOf({'match': {'enabled': true}}), 'match');
      expect(sourceOf({'match': {'enabled': true}, 'teamPoints': {'source': 'aggregate'}}), 'aggregate');
      expect(sourceOf({'match': {'enabled': true}, 'teamPoints': {'source': 'none'}}), 'none');
    });
    test('describes the source', () {
      expect(sourceLine({'match': {'enabled': true}}), startsWith('Counted from the matches'));
      expect(sourceLine({}), 'This round does not count for the teams.');
      expect(
        sourceLine({'teamPoints': {'source': 'aggregate', 'aggregate': {'count': 4, 'scoring': 'net', 'places': [2, 1]}}}),
        "Each team's best 4 net scores added up, lowest wins. 1st 2, 2nd 1.",
      );
      expect(sourceLine({'teamPoints': {'source': 'aggregate', 'aggregate': {'count': 1, 'scoring': 'gross', 'places': [1]}}}), "Each team's best 1 gross score added up, lowest wins. 1st place gets 1.");
    });
    test('reads and writes the places', () {
      expect(placesText([2, 1, 0.5]), '2, 1, ½');
      expect(parsePlaces('2, 1'), [2, 1]);
      expect(parsePlaces('2 1 ½'), [2, 1, 0.5]);
      expect(parsePlaces('1'), [1]);
      expect([parsePlaces(''), parsePlaces('1, 2'), parsePlaces('0.3'), parsePlaces('11'), parsePlaces('a'), parsePlaces('1,1,1,1,1,1,1,1,1')], everyElement(isNull));
    });
    test('explains a match that cannot count', () {
      expect(problemText('sameTeam'), contains('same team'));
      expect(problemText('mixedSide'), contains('different teams'));
      expect(problemText('noTeam'), contains('no team'));
      expect(problemText(null), '');
    });
    test('lists a round\'s totals in the tournament\'s team order', () {
      final order = teamBoardOf(doc([['Aces', 0, 0, 0], ['Birdies', 0, 0, 0]])).rows;
      final totals = {'Birdies': {'points': 1, 'projected': 1.5}, 'Aces': {'points': 2, 'projected': 2}};
      expect(roundTotalsLine(totals, order), 'Aces 2, Birdies 1');
      expect(roundTotalsLine(totals, order, projected: true), 'Aces 2, Birdies 1½');
      expect(roundTotalsLine(null, order), '');
    });
  });
}

void potTests() {
  group('the team pot', () {
    test('reads and writes the split', () {
      expect(potPlacesText([100]), 'winner takes all');
      expect(potPlacesText([70, 30]), '70% / 30%');
      expect(parsePotPlaces('70, 30'), [70, 30]);
      expect(parsePotPlaces('50/30/20'), [50, 30, 20]);
      expect(parsePotPlaces('100'), [100]);
      expect([parsePotPlaces('60, 30'), parsePotPlaces('30, 70'), parsePotPlaces('50.5, 49.5'), parsePotPlaces('')], everyElement(isNull));
    });
    test('describes the pot and who is paid', () {
      final p = potViewOf({
        'entryCents': 2000,
        'potCents': 8000,
        'playerCount': 4,
        'final': false,
        'places': [100],
        'tie': 'split',
        'teams': [
          {'teamId': 'A', 'rank': 1, 'tied': false, 'shareCents': 8000},
          {'teamId': 'B', 'rank': 2, 'tied': false, 'shareCents': 0},
        ],
        'nets': {'a1': 2000},
      })!;
      expect(potHeadline(p), r'Pot $80 from 4 players ($20 each), winner takes all. If it ended now.');
      expect(potShareLines(p, {'A': 'Aces', 'B': 'Birdies'}), [r'Aces take $80']);
    });
    test('says when teams tie, wait for a tiebreaker, or get everything back', () {
      final tied = potViewOf({
        'entryCents': 1000,
        'potCents': 3000,
        'playerCount': 3,
        'final': true,
        'places': [70, 30],
        'pending': true,
        'tie': 'tiebreak',
        'teams': [
          {'teamId': 'A', 'rank': 1, 'tied': true, 'shareCents': 1500},
          {'teamId': 'B', 'rank': 1, 'tied': true, 'shareCents': 1500},
          {'teamId': 'C', 'rank': 3, 'tied': false, 'shareCents': 0},
        ],
      })!;
      expect(potShareLines(tied, {'A': 'Aces', 'B': 'Birdies'}), [r'Aces and Birdies share $30 (tied)', 'Waiting for the tiebreaker: the organizer names the winner of the tie for first.']);
      expect(potShareLines(potViewOf({'returned': true})!, {}), ['Nobody has team points, so every entry goes back.']);
      expect(potViewOf(null), isNull);
    });
  });
}

void cupTests() {
  test('the scoreboard carries the cup announcement while it stands', () {
    final banner = {'kind': 'decided', 'leaderName': 'Aces', 'standings': [], 'sealed': []};
    expect(teamBoardOf({'enabled': true, 'teams': [], 'cup': {'state': 'won', 'banner': banner}}).banner?['kind'], 'decided');
    expect(teamBoardOf({'enabled': true, 'teams': [], 'cup': {'state': 'open', 'banner': null}}).banner, isNull);
    expect(teamBoardOf({'enabled': true, 'teams': []}).banner, isNull);
  });
  test('credits every part that sealed it, and says nothing when none did', () {
    String name(String id) => const {'a': 'Jake', 'b': 'Sam', 'c': 'Alex', 'd': 'Dana'}[id] ?? id;
    final data = {
      'leaderName': 'Aces',
      'standings': [
        {'name': 'Aces', 'points': 14.5},
        {'name': 'Birdies', 'points': 11},
      ],
      'sealed': [
        {'playerId': 'a', 'hole': 16, 'margin': '3&2', 'winnerIds': ['a'], 'loserIds': ['b']},
        {'playerId': 'c', 'hole': 17, 'margin': '2&1', 'winnerIds': ['c', 'd'], 'loserIds': ['b']},
      ],
    };
    expect(
      cupLine('decided', data, name),
      'Aces win the cup! Aces 14½, Birdies 11. Jake sealed it by winning hole 16 (3&2) against Sam; Alex sealed it by winning hole 17 (2&1) against Sam.',
    );
    expect(cupLine('decided', {'leaderName': 'Aces', 'standings': [], 'sealed': []}, name), 'Aces win the cup!');
  });
}

void aggregateFormatTests() {
  test('the team points line says whose scores are added up', () {
    final stroke = aggregateSetupOf({'teamPoints': {'source': 'aggregate', 'aggregate': {'count': 4, 'scoring': 'gross', 'places': [2, 1]}}});
    expect(stroke.stableford, false);
    expect(aggregateLine(stroke), "Each team's best 4 gross scores added up, lowest wins. 1st 2, 2nd 1.");
    final sf = aggregateSetupOf({'teamPoints': {'source': 'aggregate', 'aggregate': {'count': 3, 'format': 'stableford', 'places': [1]}}});
    expect(sf.stableford, true);
    expect(aggregateLine(sf), "Each team's best 3 Stableford totals added up, highest wins. 1st place gets 1.");
  });

  test('the count box starts at the smallest team\'s size', () {
    expect(defaultTeamCount([4, 4]), 4);
    expect(defaultTeamCount([4, 3, 4]), 3);
    expect(defaultTeamCount([2, 5]), 2);
    // Teams with nobody on them are ignored, and with nothing to go on it stays at 4.
    expect(defaultTeamCount([0, 3]), 3);
    expect(defaultTeamCount(const <int>[]), 4);
    // Never past the box's own range.
    expect(defaultTeamCount([20, 30]), 12);
  });
}
