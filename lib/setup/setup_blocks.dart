import 'package:flutter/material.dart';

import '../round_mode/rm_theme.dart';

// Building blocks for the setup screens, on top of round mode's own (RmGameCard, RmSegments, ...). Everything that is a
// list with an action has that action at the TOP of the list (a long list must never push its button off screen).

/// A small spaced-out caps heading above a group of rows: IN PLAY, SETTING UP.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.padding = const EdgeInsets.fromLTRB(0, 18, 0, 8), this.trailing});

  final String text;
  final EdgeInsets padding;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(child: Text(text, style: TextStyle(color: rm.muted, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.5))),
          ?trailing,
        ],
      ),
    );
  }
}

/// A rounded card row: surface fill, a 1px outline (a game colour or the plain line), tap to open.
class SetupCard extends StatelessWidget {
  const SetupCard({super.key, required this.child, this.onTap, this.color, this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 14)});

  final Widget child;
  final VoidCallback? onTap;
  final Color? color;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final body = Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: padding,
      decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: color ?? rm.line)),
      child: child,
    );
    if (onTap == null) return body;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: body);
  }
}

/// A small rounded word on the right of a card: SETTING UP, LIVE, PRIVATE.
class StatusPill extends StatelessWidget {
  const StatusPill(this.text, {super.key, this.color, this.dot});

  final String text;
  final Color? color;
  // A filled dot before the word (the red one for LIVE).
  final Color? dot;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: rm.raised, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot != null) ...[Container(width: 8, height: 8, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)), const SizedBox(width: 6)],
          Text(text, style: TextStyle(color: color ?? rm.text, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1)),
        ],
      ),
    );
  }
}

/// One big choice with a radio mark: Private / Public.
class ChoiceCard extends StatelessWidget {
  const ChoiceCard({super.key, required this.icon, required this.title, required this.text, required this.selected, required this.onTap});

  final IconData icon;
  final String title;
  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Semantics(
      button: true,
      selected: selected,
      label: title,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: EdgeInsets.all(selected ? 15 : 16),
          decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: selected ? rm.score : rm.line, width: selected ? 2 : 1)),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: rm.raised, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, color: selected ? rm.score : rm.muted, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(color: rm.text, fontSize: 16, fontWeight: FontWeight.w800)),
                    if (text.isNotEmpty) ...[const SizedBox(height: 2), Text(text, style: TextStyle(color: rm.muted, fontSize: 13))],
                  ],
                ),
              ),
              Icon(selected ? Icons.check_circle : Icons.radio_button_unchecked, color: selected ? rm.score : rm.line, size: 24),
            ],
          ),
        ),
      ),
    );
  }
}

/// A tappable box that looks like a text field and opens a picker: Starts / Ends.
class PickBox extends StatelessWidget {
  const PickBox({super.key, required this.label, required this.value, required this.onTap, this.placeholder = 'Not set'});

  final String label;
  final String? value;
  final String placeholder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: rm.line)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: rm.muted, fontSize: 12)),
              const SizedBox(height: 2),
              Text(value ?? placeholder, style: TextStyle(color: value == null ? rm.muted : rm.text, fontSize: 16, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}
