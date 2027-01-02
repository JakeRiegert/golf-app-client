import 'package:flutter/material.dart';

import '../round_mode/rm_theme.dart';

// The colours a team can wear. All are bright enough to read on the dark theme. A team's colour is stored as #RRGGBB.
const teamPalette = <String>[
  '#4DA3FF', // blue
  '#FF5C8A', // pink
  '#2EE6A6', // mint
  '#FFB020', // amber
  '#8B7CFF', // violet
  '#3DD6F5', // cyan
  '#B6E34A', // lime
  '#FF8A4C', // orange
  '#E5484D', // red
  '#D0D5E8', // silver
];

/// The first palette colour no team is using yet, so a new team starts with a colour of its own. Falls back to the
/// first colour once all are taken.
String nextUnusedTeamColor(Iterable<String?> used) {
  final taken = {for (final c in used) if (c != null) c.toUpperCase()};
  return teamPalette.firstWhere((c) => !taken.contains(c), orElse: () => teamPalette.first);
}

Color? parseTeamColor(Object? hex) {
  if (hex is! String || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(hex)) return null;
  return Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));
}

/// A row of colour dots; the picked one has a ring and a tick.
class TeamColorSwatches extends StatelessWidget {
  const TeamColorSwatches({super.key, required this.selected, required this.onSelect});

  final String? selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final hex in teamPalette)
          Semantics(
            button: true,
            selected: hex == selected?.toUpperCase(),
            label: 'Colour $hex',
            child: GestureDetector(
              onTap: () => onSelect(hex),
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: parseTeamColor(hex),
                  shape: BoxShape.circle,
                  border: Border.all(color: hex == selected?.toUpperCase() ? rm.text : Colors.transparent, width: 3),
                ),
                child: hex == selected?.toUpperCase() ? Icon(Icons.check, size: 20, color: rm.bg) : null,
              ),
            ),
          ),
      ],
    );
  }
}
