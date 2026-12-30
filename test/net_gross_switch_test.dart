import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/round_mode/blocks.dart';
import 'package:golf_app_client/round_mode/rm_theme.dart';

void main() {
  testWidgets('the Gross | Net switch shows the view it is on and reports a flip', (tester) async {
    var net = true;
    await tester.pumpWidget(MaterialApp(
      theme: roundModeTheme(),
      home: Scaffold(
        body: StatefulBuilder(builder: (context, setState) => NetGrossSwitch(net: net, accent: Colors.green, onChanged: (v) => setState(() => net = v))),
      ),
    ));
    expect(tester.widget<Switch>(find.byKey(const ValueKey('net-switch'))).value, isTrue);
    await tester.tap(find.byKey(const ValueKey('net-switch')));
    await tester.pump();
    expect(net, isFalse);
    expect(tester.widget<Switch>(find.byKey(const ValueKey('net-switch'))).value, isFalse);
  });
}
