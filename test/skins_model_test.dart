import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/skins_model.dart';

void main() {
  String name(String id) => {'a': 'Alex', 's': 'Sam'}[id] ?? id;

  test('money shows whole dollars plainly and cents when there are some', () {
    expect(money(1000), r'$10');
    expect(money(3333), r'$33.33');
    expect(money(5), r'$0.05');
    expect(money(-1000, signed: true), r'-$10');
    expect(money(5000, signed: true), r'+$50');
    expect(money(0, signed: true), r'$0');
  });

  test('each hole reads as a sentence', () {
    expect(holeLine({'hole': 1, 'status': 'won', 'winnerId': 'a', 'score': 3}, name), 'Hole 1: Alex wins with 3');
    expect(holeLine({'hole': 2, 'status': 'tied', 'score': 4, 'leaders': ['a', 's']}, name), 'Hole 2: tied at 4 (Alex, Sam), no skin');
    expect(holeLine({'hole': 3, 'status': 'none'}, name), 'Hole 3: no skin');
    expect(holeLine({'hole': 3, 'status': 'none', 'cutShort': true}, name), 'Hole 3: no skin (not played by everyone, so it does not count)');
    expect(holeLine({'hole': 4, 'status': 'open', 'waitingOn': 2, 'leaders': ['s'], 'score': 3}, name), 'Hole 4: waiting on 2, low so far 3 (Sam)');
    expect(holeLine({'hole': 6, 'status': 'won', 'winnerId': 'me', 'score': 3}, (_) => 'You'), 'Hole 6: You win with 3');
    expect(holeLine({'hole': 6, 'status': 'won', 'winnerId': 'a', 'score': 4, 'skins': 3}, name), 'Hole 6: Alex wins 3 skins with 4');
    expect(holeLine({'hole': 6, 'status': 'won', 'winnerId': 'a', 'score': 4, 'skins': 1, 'grossBreak': true}, name), 'Hole 6: Alex wins with 4, low gross broke the tie');
    expect(holeLine({'hole': 2, 'status': 'tied', 'score': 4, 'leaders': ['a', 's'], 'carries': true}, name), 'Hole 2: tied at 4 (Alex, Sam), the skin carries to the next hole');
    expect(holeLine({'hole': 3, 'status': 'none', 'carries': true}, name), 'Hole 3: no skin, it carries to the next hole');
    expect(holeLine({'hole': 7, 'status': 'open', 'waitingOn': 0, 'waitingForEarlier': true, 'leaders': ['a'], 'score': 4}, name), 'Hole 7: waiting on an earlier hole');
    expect(holeLine({'hole': 5, 'status': 'open', 'waitingOn': 4, 'leaders': [], 'score': null}, name), 'Hole 5: waiting on 4');
  });

  test('the review line says what was chosen', () {
    expect(termsLine(everyone: false, unansweredIn: false, net: true, entryCents: 1000), r'$10 entry · net · ties wash · players choose, unanswered are OUT · locks when play starts');
    expect(termsLine(everyone: true, unansweredIn: false, net: false), 'gross · ties wash · everyone is in · locks when play starts');
    expect(termsLine(everyone: true, unansweredIn: false, net: true, carryOver: true), 'net · ties carry over · everyone is in · locks when play starts');
    expect(termsLine(everyone: true, unansweredIn: false, net: true, grossBreaksTie: true), 'net · low gross breaks net ties, other ties wash · everyone is in · locks when play starts');
    expect(termsLine(everyone: true, unansweredIn: false, net: true, grossBreaksTie: true, carryOver: true), 'net · low gross breaks net ties, other ties carry over · everyone is in · locks when play starts');
    // Low gross means nothing in a gross game.
    expect(termsLine(everyone: true, unansweredIn: false, net: false, grossBreaksTie: true), 'gross · ties wash · everyone is in · locks when play starts');
  });

  test('the settle-up list reads as who pays whom and where each person stands', () {
    expect(transferLine({'fromId': 'a', 'toId': 's', 'cents': 2000}, name), r'Alex pays Sam $20');
    expect(transferLine({'fromId': 'me', 'toId': 's', 'cents': 550}, (id) => id == 'me' ? 'You' : name(id)), r'You pay Sam $5.50');
    expect(transferLine({'fromId': 's', 'toId': 'me', 'cents': 1000}, (id) => id == 'me' ? 'You' : name(id)), r'Sam pays you $10');
    expect(balanceLine('Sam', 2000), r'Sam is owed $20');
    expect(balanceLine('You', -1000), r'You owe $10');
    expect(balanceLine('Alex', -1000), r'Alex owes $10');
    expect(balanceLine('You', 0), 'You are square');
    expect(balanceLine('Jo', 0), 'Jo is square');
  });

  test('an entry amount must be a real one with at most two decimals', () {
    expect(parseEntry('10'), 10);
    expect(parseEntry(r' $2.50 '), 2.5);
    for (final bad in ['', '0', '-5', '1.005', '10001', 'ten']) {
      expect(parseEntry(bad), isNull, reason: bad);
    }
  });

  group('the evening-before notice and the plan', () {
    test('starts at 6pm the day before the round', () {
      expect(skinsNoticeFrom('2026-11-14'), DateTime(2026, 11, 13, 18));
      expect(skinsNoticeFrom('2026-11-01'), DateTime(2026, 10, 31, 18));
      expect(skinsNoticeFrom('2026-01-01'), DateTime(2025, 12, 31, 18));
      expect(skinsNoticeFrom(null), isNull);
      expect(skinsNoticeFrom('soon'), isNull);
    });

    test('is due from then on, and not before', () {
      expect(skinsNoticeDue('2026-11-14', DateTime(2026, 11, 13, 17, 59)), isFalse);
      expect(skinsNoticeDue('2026-11-14', DateTime(2026, 11, 13, 18)), isTrue);
      expect(skinsNoticeDue('2026-11-14', DateTime(2026, 11, 14, 7)), isTrue);
      expect(skinsNoticeDue('2026-11-14', DateTime(2026, 11, 20)), isTrue);
      expect(skinsNoticeDue(null, DateTime(2026, 11, 14)), isFalse);
    });

    test('says what the organizer chose for the event', () {
      expect(eventPlanLine(null), 'Not set up yet.');
      expect(eventPlanLine('none'), 'No skins.');
      expect(eventPlanLine('each'), 'Skins are set up round by round.');
      expect(eventPlanLine('same', terms: r'$10 entry · gross'), r'Same skins setup every round: $10 entry · gross');
    });

    test('counts the rounds a shared answer would reach', () {
      Map<String, dynamic> round(String status, {bool on = true, String participation = 'choose'}) =>
          {'status': status, 'skins': {'enabled': on, 'participation': participation}};
      expect(openChooseRounds([round('scheduled'), round('scheduled'), round('live'), round('scheduled', on: false), round('scheduled', participation: 'everyone')]), 2);
      expect(openChooseRounds([]), 0);
      expect(openChooseRounds([{'status': 'scheduled'}]), 0);
    });

    test("words a playing group's own game, which always has players choose", () {
      expect(groupTermsLine(net: false, entryCents: 500), r"$5 entry · gross · ties wash · players choose, unanswered are OUT · locks when your group's first score is entered");
      expect(groupTermsLine(net: true, entryCents: 1000, grossBreaksTie: true, carryOver: true),
          r"$10 entry · net · low gross breaks net ties, other ties carry over · players choose, unanswered are OUT · locks when your group's first score is entered");
      // Low gross means nothing in a gross game.
      expect(groupTermsLine(net: false, grossBreaksTie: true, carryOver: true), contains('gross · ties carry over'));
    });

    test('knows when a group has a score, so its skins can no longer be set up', () {
      expect(groupHasScores([]), isFalse);
      expect(groupHasScores([{'holes': {}}, {'playerId': 'a'}]), isFalse);
      expect(groupHasScores([{'holes': {}}, {'holes': {'1': {'strokes': 4}}}]), isTrue);
    });

    test("shows a round's pot and the pots of its groups' own games on the money board", () {
      expect(roundMoneyLine({'number': 1, 'potCents': 4000, 'status': 'live'}), r'Round 1: pot $40 · live');
      expect(roundMoneyLine({'kind': 'matchMoney', 'number': 2, 'entryCents': 500, 'status': 'finalized'}), r'Round 2 matches: $5 a point · finalized');
      expect(roundMoneyLine({'kind': 'teamPot', 'potCents': 8000, 'status': 'live'}), r'Team pot: pot $80 · still to finish');
      expect(roundMoneyLine({'kind': 'teamPot', 'potCents': 8000, 'status': 'finalized'}), r'Team pot: pot $80 · final');
      expect(roundMoneyLine({'number': 2, 'potCents': 0, 'status': 'cancelled'}), r'Round 2: pot $0 · cancelled, entries returned');
      expect(roundMoneyLine({'number': 1, 'entryCents': 1000, 'potCents': 4000, 'groupPotCents': 1000, 'groupGames': 1, 'status': 'live'}),
          r'Round 1: pot $40, group game $10 · live');
      expect(roundMoneyLine({'number': 3, 'entryCents': 0, 'potCents': 0, 'groupPotCents': 1500, 'groupGames': 2, 'status': 'finalized'}),
          r'Round 3: group games $15 · finalized');
    });

    test('words the tick for one round and for several', () {
      expect(sameAnswerLine(1), contains('the other 1 round that has not started'));
      expect(sameAnswerLine(3), contains('the other 3 rounds that have not started'));
    });
  });
}
