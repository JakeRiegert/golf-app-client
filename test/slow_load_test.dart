import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/slow_load.dart';

void main() {
  testWidgets('retries by itself, then offers a button instead of spinning forever', (tester) async {
    var retries = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SlowLoad(onRetry: () => retries++))));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pump(const Duration(seconds: 9));
    expect(retries, 1);
    expect(find.text('Still loading, trying again…'), findsOneWidget);

    await tester.pump(const Duration(seconds: 9));
    expect(retries, 2);

    await tester.pump(const Duration(seconds: 9));
    expect(retries, 2);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Try again'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(retries, 3);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    // Leave no timer running.
    await tester.pumpWidget(const SizedBox());
  });
}
