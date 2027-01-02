import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/setup/team_colors.dart';

void main() {
  test('a new team gets the first colour nobody has', () {
    expect(nextUnusedTeamColor([]), '#4DA3FF');
    expect(nextUnusedTeamColor(['#4DA3FF', null]), '#FF5C8A');
    expect(nextUnusedTeamColor(['#ff5c8a']), '#4DA3FF');
    expect(nextUnusedTeamColor(teamPalette), teamPalette.first);
  });

  test('parses #RRGGBB only', () {
    expect(parseTeamColor('#FF0000')!.toARGB32(), 0xFFFF0000);
    expect(parseTeamColor('red'), isNull);
    expect(parseTeamColor(null), isNull);
  });
}
