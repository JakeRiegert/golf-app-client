import 'package:flutter/material.dart';

import '../rounds_section.dart' show playerNameOf;
import 'rm_theme.dart';

// The shared building blocks of the real app's look: a folded game card you tap to open, a money chip, a hole tile, the
// three-score row for any head to head, and a bar row. Every game board is built from these so they feel like one app.
// Sizes are fixed small numbers here on purpose: they are used inside cards that already scale with the screen width.

/// A game's folded card: a coloured outline, a title, a chevron when it can be opened, and its headline inside.
class RmGameCard extends StatelessWidget {
  const RmGameCard({super.key, required this.color, required this.title, required this.child, this.onTap, this.status});

  final Color color;
  final String title;
  final Widget child;
  // Tapping opens the detail screen; null means there is nothing more to see.
  final VoidCallback? onTap;
  // A small word on the right of the title, such as LIVE or FINAL.
  final String? status;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final body = Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: color)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 1.5))),
              if (status != null) Padding(padding: const EdgeInsets.only(right: 6), child: Text(status!, style: TextStyle(color: rm.muted, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1))),
              if (onTap != null) Icon(Icons.chevron_right, color: rm.muted, size: 20),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
    if (onTap == null) return body;
    return Semantics(button: true, label: '$title, open', child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: body));
  }
}

/// A rounded chip with a name and an amount, tinted with the player's colour.
class MoneyChip extends StatelessWidget {
  const MoneyChip({super.key, required this.label, required this.amount, required this.color, this.strong = false});

  final String label;
  final String amount;
  final Color color;
  // Draws the chip a little brighter (it is the person looking at the screen).
  final bool strong;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: color.withValues(alpha: strong ? 0.3 : 0.16), borderRadius: BorderRadius.circular(8)),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: label, style: const TextStyle(fontWeight: FontWeight.w700)),
          TextSpan(text: '  $amount'),
        ]),
        style: TextStyle(color: Color.lerp(color, Colors.white, 0.55), fontSize: 13),
      ),
    );
  }
}

/// A square tile for one hole: the hole number small, and a mark under it (a winner's initial, a dash for no result).
class HoleTile extends StatelessWidget {
  const HoleTile({super.key, required this.hole, required this.mark, this.color, this.selected = false, this.onTap, this.solid = false, this.sub});

  final int hole;
  final String mark;
  // Fills the tile with the colour (a winner) instead of tinting it.
  final bool solid;
  // A small line under the mark, such as the hole's yardage.
  final String? sub;
  // Null draws the dashed "nothing happened here" tile.
  final Color? color;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final c = color;
    final tile = AspectRatio(
      aspectRatio: 1,
      child: Container(
        decoration: BoxDecoration(
          color: solid ? c : c?.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: selected ? rm.text : (c ?? rm.line), width: selected ? 2 : 1),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('$hole', style: TextStyle(color: solid && c != null ? rm.onAccent.withValues(alpha: 0.7) : rm.muted, fontSize: 9)),
                Text(mark, style: TextStyle(color: c == null ? rm.muted : (solid ? rm.onAccent : Color.lerp(c, Colors.white, 0.6)), fontSize: 13, fontWeight: FontWeight.w800)),
                if (sub != null) Text(sub!, style: TextStyle(color: solid && c != null ? rm.onAccent.withValues(alpha: 0.7) : rm.muted, fontSize: 8)),
              ],
            ),
          ),
        ),
      ),
    );
    return onTap == null ? tile : GestureDetector(onTap: onTap, child: tile);
  }
}

/// The three-score row of a head to head: a score on each side, and in the middle, in grey, how it stands (or the magic
/// number). Used for a match, a day's team points and the cup.
class ThreeScore extends StatelessWidget {
  const ThreeScore({super.key, required this.leftName, required this.leftScore, required this.rightName, required this.rightScore, required this.middle, this.middleSub, this.leftColor, this.rightColor, this.big = false});

  final String leftName;
  final String leftScore;
  final String rightName;
  final String rightScore;
  final String middle;
  final String? middleSub;
  final Color? leftColor;
  final Color? rightColor;
  // The large version for the top of a detail screen.
  final bool big;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final scoreSize = big ? 34.0 : 22.0;
    Widget side(String name, String score, Color? color, CrossAxisAlignment align) => Column(
          crossAxisAlignment: align,
          children: [
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: rm.muted, fontSize: big ? 13 : 12)),
            Text(score, style: TextStyle(color: color ?? rm.text, fontSize: scoreSize, fontWeight: FontWeight.w800, height: 1.1)),
          ],
        );
    return Row(
      children: [
        Expanded(child: side(leftName, leftScore, leftColor, CrossAxisAlignment.start)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(middle, textAlign: TextAlign.center, style: TextStyle(color: rm.muted, fontSize: big ? 16 : 13, fontWeight: FontWeight.w700)),
              if (middleSub != null) Text(middleSub!, textAlign: TextAlign.center, style: TextStyle(color: rm.muted, fontSize: 11)),
            ],
          ),
        ),
        Expanded(child: side(rightName, rightScore, rightColor, CrossAxisAlignment.end)),
      ],
    );
  }
}

/// One row of a bar list: a label, a bar as long as [fraction] (0 to 1) of the space, and a value.
class BarRow extends StatelessWidget {
  const BarRow({super.key, required this.label, required this.value, required this.fraction, required this.color});

  final String label;
  final String value;
  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(width: 56, child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: rm.text, fontSize: 13))),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => Align(
                alignment: Alignment.centerLeft,
                child: Container(height: 8, width: box.maxWidth * fraction.clamp(0.0, 1.0), decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4))),
              ),
            ),
          ),
          SizedBox(width: 44, child: Text(value, textAlign: TextAlign.right, style: TextStyle(color: rm.text, fontSize: 13, fontWeight: FontWeight.w700))),
        ],
      ),
    );
  }
}

/// Looks up the display names for [ids] (cached by the app), then builds with a lookup that says "You" for [uid].
class WithNames extends StatelessWidget {
  const WithNames({super.key, required this.ids, required this.uid, required this.builder});

  final Iterable<String> ids;
  final String uid;
  final Widget Function(BuildContext context, String Function(String id) name, String Function(String id) rawName) builder;

  @override
  Widget build(BuildContext context) {
    final list = ids.toSet().toList()..sort();
    return FutureBuilder<List<String>>(
      future: Future.wait([for (final id in list) playerNameOf(id)]),
      builder: (context, snap) {
        // A result for an earlier, shorter list of ids can still be held while the new one loads: ignore it.
        final names = snap.data != null && snap.data!.length == list.length ? snap.data : null;
        final byId = {for (var i = 0; i < list.length; i++) list[i]: names == null ? '...' : names[i]};
        String raw(String id) => byId[id] ?? '...';
        String shown(String id) => id == uid ? 'You' : raw(id);
        return builder(context, shown, raw);
      },
    );
  }
}

/// A row of chips on one line: centred when they all fit, and a sideways scroll (never a second row) when they do not.
class ScrollChips extends StatelessWidget {
  const ScrollChips({super.key, required this.children, this.spacing = 6, this.alignStart = false});

  final List<Widget> children;
  final double spacing;
  // Left-aligned instead of centred when there is room (a filter row that sits under a left-aligned heading).
  final bool alignStart;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        // Always scrollable by drag, including with a mouse on the web.
        physics: const ClampingScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: box.hasBoundedWidth ? box.maxWidth : 0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: alignStart ? MainAxisAlignment.start : MainAxisAlignment.center,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) SizedBox(width: spacing),
                children[i],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A row of equal-width choices (Front / Back / Total, Net / Gross): the picked one is outlined in the accent colour.
class RmSegments extends StatelessWidget {
  const RmSegments({super.key, required this.labels, required this.selected, required this.onSelect, this.accent, this.disabled = const {}});
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;
  // The outline colour of the picked choice (amber when not given).
  final Color? accent;
  // Choices that cannot be picked right now (drawn dim, taps ignored).
  final Set<int> disabled;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Semantics(
              button: true,
              selected: i == selected,
              label: labels[i],
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: disabled.contains(i) ? null : () => onSelect(i),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == selected ? rm.raised : rm.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: i == selected ? (accent ?? rm.skins) : rm.line),
                  ),
                  child: Text(labels[i], style: TextStyle(color: disabled.contains(i) ? rm.muted.withValues(alpha: 0.4) : (i == selected ? rm.text : rm.muted), fontWeight: i == selected ? FontWeight.w800 : FontWeight.w500)),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// The small Gross | Net switch under a board, on the right. [net] is the view shown; [accent] colours the Net side.
class NetGrossSwitch extends StatelessWidget {
  const NetGrossSwitch({super.key, required this.net, required this.onChanged, required this.accent});
  final bool net;
  final ValueChanged<bool> onChanged;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Gross', style: TextStyle(color: net ? rm.muted : rm.text, fontSize: 12, fontWeight: FontWeight.w700)),
            Transform.scale(
              scale: 0.75,
              child: Switch(
                key: const ValueKey('net-switch'),
                value: net,
                onChanged: onChanged,
                activeThumbColor: rm.onAccent,
                activeTrackColor: accent,
                inactiveThumbColor: rm.text,
                inactiveTrackColor: rm.raised,
                trackOutlineColor: WidgetStatePropertyAll(rm.line),
              ),
            ),
            Text('Net', style: TextStyle(color: net ? rm.text : rm.muted, fontSize: 12, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}

