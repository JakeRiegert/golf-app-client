import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/round_mode/match_card.dart';
import 'package:golf_app_client/round_mode/rm_theme.dart';

void main() {
  const rm = RmColors.dark;
  final tournamentTeams = {
    'teams': [
      {'teamId': 'pine', 'name': 'Pine', 'color': '#3DD6A3'},
      {'teamId': 'straw', 'name': 'Straw', 'color': '#F0C94A'},
    ],
  };

  test('a match line takes its two teams\' colours, in side order', () {
    final colors = teamMatchColors({
      'matches': [
        {'matchId': 'm1', 'teams': ['pine', 'straw']},
        {'matchId': 'm2', 'teams': ['straw', 'pine']},
      ],
    }, tournamentTeams, rm);
    expect(colors['m1']![0].toARGB32(), 0xFF3DD6A3);
    expect(colors['m1']![1].toARGB32(), 0xFFF0C94A);
    expect(colors['m2']![0].toARGB32(), 0xFFF0C94A);
  });

  test('a line without two known teams gets no colours', () {
    expect(teamMatchColors({'matches': [{'matchId': 'm1', 'teams': null}, {'matchId': 'm2', 'teams': ['pine', 'ghost']}]}, tournamentTeams, rm), isEmpty);
    expect(teamMatchColors({'matches': []}, null, rm), isEmpty);
  });
}
