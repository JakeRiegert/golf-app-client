import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/setup/tournament_groups.dart';

void main() {
  group('bucketOf', () {
    test('a tournament that has not started is being set up', () {
      expect(bucketOf({'startedAt': null, 'endDate': '2027-01-05'}, '2027-01-10'), TournamentBucket.settingUp);
    });
    test('a started one is in play until its end date passes', () {
      final t = {'startedAt': 'x', 'endDate': '2027-01-05'};
      expect(bucketOf(t, '2027-01-05'), TournamentBucket.inPlay);
      expect(bucketOf(t, '2027-01-06'), TournamentBucket.past);
    });
    test('a started one with no end date stays in play', () {
      expect(bucketOf({'startedAt': 'x'}, '2030-01-01'), TournamentBucket.inPlay);
    });
  });

  group('datesLine', () {
    test('same month, across months, one day, none', () {
      expect(datesLine('2027-01-02', '2027-01-05'), 'Jan 2–5');
      expect(datesLine('2026-12-30', '2027-01-02'), 'Dec 30 – Jan 2');
      expect(datesLine('2027-01-02', '2027-01-02'), 'Jan 2');
      expect(datesLine('2027-01-02', null), 'Jan 2');
      expect(datesLine(null, null), '');
      expect(datesLine(null, '2027-01-05'), 'until Jan 5');
    });
  });

  test('pickedDay and daysLine', () {
    expect(pickedDay('2027-01-02'), 'Sat, Jan 2');
    expect(pickedDay(null), '');
    expect(daysLine('2027-01-02', '2027-01-05'), '4 days');
    expect(daysLine('2027-01-02', '2027-01-02'), '1 day');
    expect(daysLine('2027-03-13', '2027-03-15'), '3 days');
    expect(daysLine('2027-01-05', '2027-01-02'), isNull);
    expect(daysLine(null, '2027-01-02'), isNull);
  });
}
