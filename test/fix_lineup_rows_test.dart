import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/round_mode/rm_theme.dart';
import 'package:golf_app_client/round_mode/skins_hub.dart';

// The organizer's "Fix who's in" list: a name with In and Out, the answer filled, and a tap changes it once.

Widget _app(Widget child, {double textScale = 1}) => MaterialApp(
      theme: roundModeTheme(),
      builder: (context, c) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: c!),
      home: Scaffold(body: Padding(padding: const EdgeInsets.all(20), child: child)),
    );

const _names = {'a': 'Jake', 'b': 'Sam', 'c': 'Alexandria Montgomery-Featherstonehaugh'};

FixLineupRows _rows({required Set<String> inIds, bool busy = false, required List<String> calls}) => FixLineupRows(
      ids: const ['a', 'b', 'c'],
      nameOf: (id) => _names[id]!,
      isIn: inIds.contains,
      busy: busy,
      onSet: (id, value) => calls.add('$id:${value ? 'in' : 'out'}'),
    );

// The In and Out chips of one row, in order (In first).
Finder _chip(String label, int row) => find.text(label).at(row);

void main() {
  testWidgets('shows every player with In and Out', (tester) async {
    await tester.pumpWidget(_app(_rows(inIds: {'a'}, calls: [])));
    expect(find.text('Jake'), findsOneWidget);
    expect(find.text('Sam'), findsOneWidget);
    expect(find.text('In'), findsNWidgets(3));
    expect(find.text('Out'), findsNWidgets(3));
  });

  testWidgets('tapping Out on a player who is in puts them out, tapping In on a player who is out puts them in', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(_app(_rows(inIds: {'a'}, calls: calls)));
    await tester.tap(_chip('Out', 0)); // Jake is in
    await tester.tap(_chip('In', 1)); // Sam is out
    expect(calls, ['a:out', 'b:in']);
  });

  testWidgets('the answer a player already has does nothing when tapped again', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(_app(_rows(inIds: {'a'}, calls: calls)));
    await tester.tap(_chip('In', 0)); // Jake is already in
    await tester.tap(_chip('Out', 1)); // Sam is already out
    expect(calls, isEmpty);
  });

  testWidgets('while a change is on its way no tap goes through', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(_app(_rows(inIds: {'a'}, busy: true, calls: calls)));
    await tester.tap(_chip('Out', 0));
    await tester.tap(_chip('In', 1));
    expect(calls, isEmpty);
  });

  testWidgets('a player who is in is drawn with the In chip filled, a player who is out with the Out chip filled', (tester) async {
    await tester.pumpWidget(_app(_rows(inIds: {'a'}, calls: [])));
    Color? fill(Finder chip) {
      final box = tester.widget<Container>(find.ancestor(of: chip, matching: find.byType(Container)).first);
      return (box.decoration as BoxDecoration).color;
    }

    final rm = RmColors.dark;
    expect(fill(_chip('In', 0)), rm.score);
    expect(fill(_chip('Out', 0)), isNull);
    expect(fill(_chip('In', 1)), isNull);
    expect(fill(_chip('Out', 1)), rm.score);
  });

  // A layout overflow is thrown during the build, so it fails here: the longest name on the narrowest phone with a big font.
  for (final width in [320.0, 375.0, 414.0]) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('fits at $width wide with text x$scale', (tester) async {
        tester.view.physicalSize = Size(width * 3, 800 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_app(_rows(inIds: {'a', 'c'}, calls: []), textScale: scale));
        expect(tester.takeException(), isNull);
        expect(find.text('Out'), findsNWidgets(3));
      });
    }
  }
}
