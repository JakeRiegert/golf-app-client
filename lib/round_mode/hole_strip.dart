import 'package:flutter/material.dart';

import 'rm_model.dart';
import 'rm_theme.dart';

// The row of holes at the top of the HOLE tab, laid out like the paper card: one nine at a time, with a label saying which
// nine it is. On the front nine a tenth button on the right ("Back 9") takes you to the other half; on the back nine a
// button on the far left ("Front 9") brings you back. Swiping the row does the same, and stepping from hole 9 to 10 with
// the arrows moves the row for you.

/// "FRONT NINE" or "BACK NINE" for one half of the round. Which half it is follows the hole numbers (a nine-hole round
/// that starts at 10 is the back nine).
String nineLabel(List<int> holes) {
  if (holes.isEmpty) return '';
  return holes.first >= 10 ? 'BACK NINE' : 'FRONT NINE';
}

/// Which half of the round (0 or 1) a hole is in, given the halves from [splitNines].
int halfOf(List<List<int>> halves, int hole) {
  for (var i = 0; i < halves.length; i++) {
    if (halves[i].contains(hole)) return i;
  }
  return 0;
}

class HoleStrip extends StatefulWidget {
  const HoleStrip({super.key, required this.holes, required this.current, required this.done, required this.parOf, required this.onPick, this.syncToken = 0});

  final List<int> holes;
  final int current;
  // Holes every player in the group has saved.
  final Map<int, bool> done;
  final int Function(int hole) parOf;
  final ValueChanged<int> onPick;
  // A new number means "show the current hole's nine again", even if the hole itself did not change (the tab was left and
  // come back to, or the scorecard asked for a hole), because you may have swiped the row to the other nine in between.
  final int syncToken;

  @override
  State<HoleStrip> createState() => _HoleStripState();
}

class _HoleStripState extends State<HoleStrip> {
  late final List<List<int>> _halves = splitNines(widget.holes);
  late final PageController _page = PageController(initialPage: halfOf(_halves, widget.current));

  @override
  void didUpdateWidget(HoleStrip old) {
    super.didUpdateWidget(old);
    // The hole changed (arrows, Save, a jump from the scorecard): bring its half into view. Swiping the row alone does not
    // change the hole, so it is never pulled back.
    if ((old.current != widget.current || old.syncToken != widget.syncToken) && _page.hasClients) {
      final want = halfOf(_halves, widget.current);
      if ((_page.page ?? want).round() != want) {
        _page.animateToPage(want, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    }
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _show(int half) => _page.animateToPage(half, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);

  @override
  Widget build(BuildContext context) {
    final two = _halves.length > 1;
    return LayoutBuilder(
      builder: (context, box) {
        // Everything is sized from the width the row actually gets, so it adapts to the screen: a hole button is a fixed
        // share of the row and the end button is a larger fixed share, and the type grows and shrinks with its button.
        final sizes = StripSizes.forWidth(box.maxWidth, twoHalves: two);
        if (!two) return _HalfRow(holes: _halves.first, strip: widget, nav: null, sizes: sizes);
        return SizedBox(
          height: sizes.chipHeight + 34,
          child: PageView(
            key: const ValueKey('hole-strip-pages'),
            controller: _page,
            children: [
              _HalfRow(holes: _halves[0], strip: widget, sizes: sizes, nav: _Nav(label: 'BACK 9', range: '${_halves[1].first}–${_halves[1].last} ›', forward: true, onTap: () => _show(1))),
              _HalfRow(holes: _halves[1], strip: widget, sizes: sizes, nav: _Nav(label: 'FRONT 9', range: '‹ ${_halves[0].first}–${_halves[0].last}', forward: false, onTap: () => _show(0))),
            ],
          ),
        );
      },
    );
  }
}

/// The sizes of the row for one screen width. A hole button takes [holeFlex] shares of the row and the end button
/// [navFlex] shares, so the end button is always about 1.7 hole buttons wide, whatever the screen. Type sizes follow the
/// width of their own button (within sensible limits) so the words stay readable on a small phone and do not float lost
/// on a big one.
class StripSizes {
  const StripSizes({required this.holeWidth, required this.navWidth, required this.chipHeight});

  static const int holeFlex = 10;
  static const int navFlex = 17;

  factory StripSizes.forWidth(double width, {required bool twoHalves}) {
    final shares = 9 * holeFlex + (twoHalves ? navFlex : 0);
    final unit = width / shares;
    final hole = unit * holeFlex;
    return StripSizes(holeWidth: hole, navWidth: unit * navFlex, chipHeight: (hole * 2.0).clamp(58.0, 78.0));
  }

  final double holeWidth;
  final double navWidth;
  final double chipHeight;

  double get number => (holeWidth * 0.5).clamp(13.0, 19.0);
  double get par => (holeWidth * 0.3).clamp(9.5, 13.0);
  double get mark => (holeWidth * 0.28).clamp(9.0, 12.0);
  double get navLabel => (navWidth * 0.23).clamp(11.0, 15.0);
  double get navRange => (navWidth * 0.19).clamp(10.0, 13.0);
}

class _Nav {
  const _Nav({required this.label, required this.range, required this.forward, required this.onTap});
  final String label;
  final String range; // the holes behind the button, with an arrow pointing the way
  final bool forward; // the button sits on the right and points right; otherwise left
  final VoidCallback onTap;
}

class _HalfRow extends StatelessWidget {
  const _HalfRow({required this.holes, required this.strip, required this.nav, required this.sizes});
  final List<int> holes;
  final HoleStrip strip;
  final _Nav? nav;
  final StripSizes sizes;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    Widget chip(int h) {
      final current = h == strip.current;
      final done = strip.done[h] == true;
      return Expanded(
        flex: StripSizes.holeFlex,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => strip.onPick(h),
            child: Container(
              key: ValueKey('hole-chip-$h'),
              height: sizes.chipHeight,
              decoration: BoxDecoration(color: current ? rm.score : (done ? rm.raised : rm.surface), borderRadius: BorderRadius.circular(10)),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Scaled down rather than wrapped, so a two-digit hole number never splits across two lines.
                  FittedBox(fit: BoxFit.scaleDown, child: Text('$h', style: TextStyle(fontWeight: FontWeight.w800, fontSize: sizes.number, color: current ? rm.onAccent : (done ? rm.text : rm.muted)))),
                  Text('${strip.parOf(h)}', style: TextStyle(fontSize: sizes.par, color: current ? rm.onAccent : rm.muted)),
                  Text(current ? '●' : (done ? '✓' : ' '), style: TextStyle(fontSize: sizes.mark, fontWeight: FontWeight.w800, color: current ? rm.onAccent : rm.score)),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget navChip(_Nav n) => Expanded(
      flex: StripSizes.navFlex,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: n.onTap,
          child: Container(
            key: ValueKey('strip-nav-${n.forward ? 'back' : 'front'}'),
            height: sizes.chipHeight,
            padding: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: rm.score, width: 1.5)),
            // Scaled down rather than wrapped, so a label never splits across two lines in the button.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(n.label, key: const ValueKey('strip-nav-label'), style: TextStyle(color: rm.score, fontSize: sizes.navLabel, fontWeight: FontWeight.w800)),
                  Text(n.range, key: const ValueKey('strip-nav-range'), style: TextStyle(color: rm.score, fontSize: sizes.navRange, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    // A short last half (a 14-hole round) keeps hole buttons the same width as a full nine.
    final pad = 9 - holes.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(nineLabel(holes), key: const ValueKey('nine-label'), style: TextStyle(color: rm.muted, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
        ),
        Row(
          children: [
            if (nav != null && !nav!.forward) navChip(nav!),
            for (final h in holes) chip(h),
            for (var i = 0; i < pad; i++) const Expanded(flex: StripSizes.holeFlex, child: SizedBox()),
            if (nav != null && nav!.forward) navChip(nav!),
          ],
        ),
      ],
    );
  }
}
