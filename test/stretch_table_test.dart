import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/stretch_table.dart';

DataTable table(int cols, int rows) => DataTable(
      columns: [for (var c = 0; c < cols; c++) DataColumn(label: Text('C$c'))],
      rows: [for (var r = 0; r < rows; r++) DataRow(cells: [for (var c = 0; c < cols; c++) DataCell(Text('$r'))])],
    );

void main() {
  testWidgets('a narrow table grows to the full width of a phone', (tester) async {
    tester.view.physicalSize = const Size(375, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StretchTable(child: table(6, 3)))));
    await tester.pump();
    await tester.pump();
    final width = tester.getSize(find.byType(DataTable)).width;
    expect(width, closeTo(375, 1.5));
  });

  testWidgets('a table wider than the screen keeps its natural width and scrolls', (tester) async {
    tester.view.physicalSize = const Size(375, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StretchTable(child: table(14, 2)))));
    await tester.pump();
    await tester.pump();
    expect(tester.getSize(find.byType(DataTable)).width, greaterThan(375));
    expect(tester.takeException(), isNull);
  });
}
