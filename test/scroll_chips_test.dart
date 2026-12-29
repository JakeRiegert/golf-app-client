import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/round_mode/blocks.dart';

Widget chip(String t) => Container(width: 80, height: 30, color: Colors.blue, child: Text(t));

void main() {
  testWidgets('chips that fit are centred on one line', (tester) async {
    tester.view.physicalSize = const Size(400, 300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ScrollChips(children: [chip('a'), chip('b')]))));
    final a = tester.getTopLeft(find.text('a')).dx;
    final b = tester.getTopRight(find.text('b')).dx;
    // 2 x 80 + 6 gap = 166 wide in 400: the margins either side are equal.
    expect(a, closeTo(400 - b, 1.5));
    expect(a, greaterThan(100));
  });

  testWidgets('chips that do not fit stay on one line and scroll sideways', (tester) async {
    tester.view.physicalSize = const Size(300, 300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ScrollChips(children: [for (var i = 0; i < 6; i++) chip('c$i')]))));
    expect(tester.takeException(), isNull);
    expect(tester.getTopLeft(find.text('c0')).dy, tester.getTopLeft(find.text('c5')).dy);
    expect(tester.getTopLeft(find.text('c5')).dx, greaterThan(300));
    await tester.drag(find.byType(SingleChildScrollView), const Offset(-600, 0));
    await tester.pump();
    expect(tester.getTopRight(find.text('c5')).dx, lessThanOrEqualTo(300.5));
  });
}
