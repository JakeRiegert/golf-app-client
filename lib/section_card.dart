import 'package:flutter/material.dart';

import 'round_mode/rm_theme.dart';

/// A board's frame: inside round mode a rounded card like the game cards (so every section lines up with the same side
/// margins and corners), and in the older light screens just the usual gap above.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final rm = Theme.of(context).extension<RmColors>();
    if (rm == null) return Padding(padding: const EdgeInsets.only(top: 16), child: child);
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: rm.line)),
      child: child,
    );
  }
}
