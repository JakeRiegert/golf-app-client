import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/best_ball_card_model.dart';
import 'package:golf_app_client/best_ball_model.dart';
import 'package:golf_app_client/round_mode/best_ball_card.dart';
import 'package:golf_app_client/round_mode/rm_theme.dart';

void main() {
  testWidgets('a four player side on a 320 wide phone fits without overflow and shows OUT, IN and the counted balls', (tester) async {
    tester.view.physicalSize = const Size(320 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final members = ['a', 'b', 'c', 'd'];
    final sheet = buildSideSheet(
      members: members,
      holes: [for (var h = 1; h <= 18; h++) h],
      parOf: (_) => 4,
      strokeIndexOf: (h) => h,
      yardsOf: (_) => 380,
      playing: const {'a': 5, 'b': 10, 'c': 0, 'd': 18},
      cards: {
        for (final m in members) m: {for (var h = 1; h <= 16; h++) h: CardBall(4 + (m.codeUnitAt(0) + h) % 3, pickup: m == 'd' && h == 5)},
      },
      count: 2,
      net: true,
    );
    const side = BestBallEntry(sideId: 's', groupId: 'g', playerIds: ['a', 'b', 'c', 'd'], thru: 16, gross: null, net: null);
    await tester.pumpWidget(MaterialApp(
      theme: roundModeTheme(),
      home: Scaffold(body: ListView(padding: const EdgeInsets.all(16), children: [SideHoleTable(sheet: sheet, side: side, name: (id) => {'a': 'Amy', 'b': 'Ben', 'c': 'Cat', 'd': 'Dan'}[id]!, uid: 'a', course: RoundCourse({'course': {'holes': [for (var i = 0; i < 18; i++) {'par': 4, 'strokeIndex': i + 1}]}}))])),
    ));
    expect(tester.takeException(), isNull);
    expect(find.text('OUT'), findsOneWidget);
    expect(find.text('IN'), findsOneWidget);
    expect(find.textContaining('*'), findsOneWidget);
    expect(find.text('Dan'), findsOneWidget);
  });
}
