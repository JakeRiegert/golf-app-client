import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/course_page.dart';

// The Course page is one scorecard-style table: Hole and Par fixed on the left, HCP and one yardage column per tee
// scrolling beside them, Out / In / Total rows, and the ratings under the table.
void main() {
  Future<void> open(WidgetTester tester, {Map? initial}) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: CoursePage(initial: initial)));
  }

  Map course() => {
    'name': 'Sample',
    'holes': [for (var i = 0; i < 18; i++) {'par': i < 9 ? 4 : 5, 'strokeIndex': i + 1}],
    'tees': [
      {'id': 't1', 'name': 'Blue', 'yards': [for (var i = 0; i < 18; i++) 300 + i], 'men': {'rating': 71.2, 'slope': 130}},
      {'id': 't2', 'name': 'White', 'yards': [for (var i = 0; i < 18; i++) 280 + i]},
      {'id': 't3', 'name': 'Red', 'yards': [for (var i = 0; i < 18; i++) 250 + i]},
    ],
  };

  testWidgets('a stored course shows as one table with totals and ratings, with no layout errors', (tester) async {
    await open(tester, initial: course());
    expect(find.text('Blue'), findsOneWidget);
    expect(find.text('White'), findsOneWidget);
    expect(find.text('Out'), findsOneWidget);
    expect(find.text('In'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    // Par: 9 x 4 out, 9 x 5 in, 81 total (the totals also appear nowhere else on the page).
    expect(find.text('36'), findsOneWidget);
    expect(find.text('45'), findsOneWidget);
    expect(find.text('81'), findsOneWidget);
    // Blue yardage 300..308 = 2736 out.
    await tester.scrollUntilVisible(find.text('Men rating'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Men rating'), findsOneWidget);
    expect(find.text('Women slope'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Add a tee adds a column', (tester) async {
    await open(tester);
    expect(find.text('No tees yet. Add one to enter yardage and ratings.'), findsOneWidget);
    await tester.tap(find.text('Add a tee'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Tips');
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(find.text('Tips'), findsOneWidget);
    expect(find.text('No tees yet. Add one to enter yardage and ratings.'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
