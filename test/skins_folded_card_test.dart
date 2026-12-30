import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/round_mode/rm_theme.dart';
import 'package:golf_app_client/round_mode/skins_hub.dart';
import 'package:golf_app_client/skins_tracker_model.dart';

Widget _app(Widget child, {double textScale = 1}) => MaterialApp(
      theme: roundModeTheme(),
      builder: (context, c) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: c!),
      home: Scaffold(body: ListView(padding: const EdgeInsets.all(16), children: [child])),
    );

Future<void> _size(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width * 3, 800 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void main() {
  // The widths phones really have, plus a larger system font: a layout overflow is thrown during the build, so it fails here.
  for (final width in [320.0, 360.0, 414.0]) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('the short skins card fits at $width wide with text x$scale (answer buttons and a long result)', (tester) async {
        await _size(tester, width);
        await tester.pumpWidget(_app(
          SkinsFoldedCard(
            onTap: () {},
            fieldResult: const Text('-\$125.50 \u00B7 final'),
            groupLabel: 'Your group',
            groupResult: const Row(mainAxisSize: MainAxisSize.min, children: [
              SkinsAnswerChip(label: "I'm in", filled: true, onTap: null),
              SizedBox(width: 6),
              SkinsAnswerChip(label: 'Out', filled: false, onTap: null),
            ]),
          ),
          textScale: scale,
        ));
        expect(tester.takeException(), isNull);
        expect(find.text("I'm in"), findsOneWidget);
        expect(find.text('Field'), findsOneWidget);
      });
    }
  }

  testWidgets('a long group result and label also fit on the narrowest phone', (tester) async {
    await _size(tester, 320);
    await tester.pumpWidget(_app(
      SkinsFoldedCard(onTap: () {}, fieldResult: const Text('Not started'), groupLabel: 'Groups', groupResult: const Text('12 games on')),
      textScale: 1.3,
    ));
    expect(tester.takeException(), isNull);
  });

  test('skinsResultText shows your money when you are in, skins when money is hidden, and live or final', () {
    SkinsTracker t({required bool money, required bool fin}) => SkinsTracker.from(
          {
            'status': fin ? 'final' : 'live',
            'totalSkins': 2,
            'holes': [
              {'hole': 1, 'status': 'won', 'winnerId': 'me', 'skins': 1, 'leaders': ['me']},
              {'hole': 2, 'status': 'won', 'winnerId': 'you', 'skins': 1, 'leaders': ['you']},
            ],
          },
          money
              ? {
                  'potCents': 2000,
                  'perSkinCents': 1000,
                  'balances': {
                    'me': {'paidIn': 500, 'net': 500},
                    'you': {'paidIn': 500, 'net': 500},
                    'out': {'paidIn': 500, 'net': -1000},
                  },
                }
              : null,
        );
    expect(skinsResultText(t(money: true, fin: true), 'me'), '+\$5 \u00B7 final');
    expect(skinsResultText(t(money: true, fin: false), 'out'), '-\$10 \u00B7 live');
    expect(skinsResultText(t(money: true, fin: false), 'stranger'), 'not in \u00B7 live');
    expect(skinsResultText(t(money: false, fin: false), 'me'), '2 skins \u00B7 live');
  });
}
