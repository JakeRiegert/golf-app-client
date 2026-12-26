import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/side_score_model.dart';
import 'package:golf_app_client/side_score_panel.dart';

// The side's card on the Score page: three taps for a par 4 (drive, approach, putt), and the score and the credits go in one save.

Widget host(Widget child) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child)));

SideEntry entry({
  int par = 4,
  int? yards = 380,
  int? savedStrokes,
  CreditsDraft? savedCredits,
  CreditsDraft? lastCredits,
  bool keepsCredits = true,
  required void Function(int, Map<String, Object?>?) onSave,
  void Function(Map<String, Object?>?)? onPickup,
}) => SideEntry(
  title: 'Jake & Sam',
  members: const ['a', 'b'],
  names: const {'a': 'Jake', 'b': 'Sam'},
  par: par,
  yards: yards,
  max: 8,
  noPickups: false,
  savedStrokes: savedStrokes,
  savedPickup: false,
  savedCredits: savedCredits ?? CreditsDraft(),
  lastCredits: lastCredits,
  keepsCredits: keepsCredits,
  handicapNote: 'Side handicap 4',
  driveNotes: const [],
  stateText: null,
  stateBad: false,
  locked: false,
  onSave: onSave,
  onPickup: onPickup ?? (_) {},
);

void main() {
  testWidgets('a par 4: pick the drive, the approach and the putt, then save the score with them', (tester) async {
    int? strokes;
    Map<String, Object?>? credits;
    await tester.pumpWidget(host(entry(onSave: (n, c) {
      strokes = n;
      credits = c;
    })));
    expect(find.text('Drive'), findsOneWidget);
    expect(find.text('Approach'), findsOneWidget);
    expect(find.text('Putt (holed)'), findsOneWidget);
    // Jake's name appears once per row (three rows).
    final jake = find.widgetWithText(ChoiceChip, 'Jake');
    final sam = find.widgetWithText(ChoiceChip, 'Sam');
    expect(jake, findsNWidgets(3));
    await tester.tap(jake.at(0)); // drive
    await tester.tap(sam.at(1)); // approach
    await tester.tap(sam.at(2)); // putt
    await tester.pump();
    await tester.tap(find.text('Save 4'));
    expect(strokes, 4);
    expect(credits, {'drive': 'a', 'approach': 'b', 'putt': 'b'});
  });

  testWidgets('a par 3 has no drive row', (tester) async {
    await tester.pumpWidget(host(entry(par: 3, yards: 160, onSave: (_, _) {})));
    expect(find.text('Drive'), findsNothing);
    expect(find.text('Approach'), findsOneWidget);
  });

  testWidgets('a short par 4 shows drove the green up front, and one tap credits the drive and the approach', (tester) async {
    Map<String, Object?>? credits;
    await tester.pumpWidget(host(entry(yards: 310, onSave: (n, c) => credits = c)));
    await tester.tap(find.widgetWithText(FilterChip, 'Drove the green (310 yds)'));
    await tester.pump();
    // Now the rows are "Drove the green" and the putt: no separate approach row.
    expect(find.text('Approach'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Jake').first);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Sam').last);
    await tester.pump();
    await tester.tap(find.text('Save 4'));
    expect(credits, {'drive': 'a', 'droveGreen': true, 'putt': 'b'});
  });

  testWidgets('on a long hole drove the green is behind More, and saved credits can be changed without changing the score', (tester) async {
    int? strokes;
    Map<String, Object?>? credits;
    await tester.pumpWidget(host(entry(
      savedStrokes: 4,
      savedCredits: CreditsDraft(drive: 'a', approach: 'b', putt: 'b'),
      onSave: (n, c) {
        strokes = n;
        credits = c;
      },
    )));
    expect(find.text('Drove the green'), findsNothing);
    expect(find.text('More (drove the green, other shots)'), findsOneWidget);
    // Nothing changed yet, so the button is disabled.
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Change to 4')).onPressed, isNull);
    // Move the putt to Jake: the score is the same, the shots are not.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Jake').last);
    await tester.pump();
    await tester.tap(find.text('Save shots'));
    expect(strokes, 4);
    expect(credits, {'drive': 'a', 'approach': 'b', 'putt': 'a'});
  });

  testWidgets('"Same as the last hole" fills the rows in one tap, and an alternate shot card has no credits at all', (tester) async {
    Map<String, Object?>? credits;
    await tester.pumpWidget(host(entry(lastCredits: CreditsDraft(drive: 'b', approach: 'a', putt: 'a'), onSave: (n, c) => credits = c)));
    await tester.tap(find.text('Same as the last hole'));
    await tester.pump();
    await tester.tap(find.text('Save 4'));
    expect(credits, {'drive': 'b', 'approach': 'a', 'putt': 'a'});

    await tester.pumpWidget(host(entry(keepsCredits: false, onSave: (n, c) => credits = c)));
    await tester.pump();
    expect(find.text('Drive'), findsNothing);
    expect(find.byType(ChoiceChip), findsNothing);
  });

  testWidgets('naming more shots than strokes is refused before it is sent (the server would drop them all)', (tester) async {
    var saved = false;
    await tester.pumpWidget(host(entry(onSave: (n, c) => saved = true)));
    // An eagle-or-better on a par 4 is 2 strokes: drive, approach and putt are 3 shots.
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byIcon(Icons.remove));
      await tester.pump();
    }
    await tester.tap(find.widgetWithText(ChoiceChip, 'Jake').at(0));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Jake').at(1));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Sam').at(2));
    await tester.pump();
    expect(find.textContaining('You named 3 shots but the score is 2'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save 2')).onPressed, isNull);
    expect(saved, isFalse);
    // Clearing the approach makes it fine.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Jake').at(1));
    await tester.pump();
    expect(find.textContaining('You named'), findsNothing);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save 2')).onPressed, isNotNull);
  });
}
