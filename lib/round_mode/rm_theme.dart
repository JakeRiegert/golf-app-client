import 'package:flutter/material.dart';

// The look of the real app, starting with round mode (the Figma file "Golf app: round mode and wrapped"). Every colour
// lives here as a token, so a high-contrast light mode for sunny courses is a second RmColors, not a rewrite.

@immutable
class RmColors extends ThemeExtension<RmColors> {
  const RmColors({
    required this.bg,
    required this.surface,
    required this.raised,
    required this.line,
    required this.text,
    required this.muted,
    required this.onAccent,
    required this.score,
    required this.skins,
    required this.match,
    required this.team,
    required this.stableford,
    required this.sides,
    required this.bogey,
    required this.live,
  });

  final Color bg;
  final Color surface;
  final Color raised;
  final Color line;
  final Color text;
  final Color muted;
  final Color onAccent;
  // The main accent, and one colour per game so a board is recognisable at a glance.
  final Color score;
  final Color skins;
  final Color match;
  final Color team;
  final Color stableford;
  final Color sides;
  final Color bogey;
  final Color live;

  static const dark = RmColors(
    bg: Color(0xFF0B1020),
    surface: Color(0xFF141B33),
    raised: Color(0xFF1E2850),
    line: Color(0xFF2A3560),
    text: Color(0xFFFFFFFF),
    muted: Color(0xFF8F9AC0),
    onAccent: Color(0xFF06251B),
    score: Color(0xFF2EE6A6),
    skins: Color(0xFFFFB020),
    match: Color(0xFF8B7CFF),
    team: Color(0xFFFF5C8A),
    stableford: Color(0xFF3DD6F5),
    sides: Color(0xFFB6E34A),
    bogey: Color(0xFFFF8A4C),
    live: Color(0xFFFF4D4D),
  );

  @override
  RmColors copyWith({Color? bg, Color? surface, Color? raised, Color? line, Color? text, Color? muted, Color? onAccent, Color? score, Color? skins, Color? match, Color? team, Color? stableford, Color? sides, Color? bogey, Color? live}) => RmColors(
    bg: bg ?? this.bg,
    surface: surface ?? this.surface,
    raised: raised ?? this.raised,
    line: line ?? this.line,
    text: text ?? this.text,
    muted: muted ?? this.muted,
    onAccent: onAccent ?? this.onAccent,
    score: score ?? this.score,
    skins: skins ?? this.skins,
    match: match ?? this.match,
    team: team ?? this.team,
    stableford: stableford ?? this.stableford,
    sides: sides ?? this.sides,
    bogey: bogey ?? this.bogey,
    live: live ?? this.live,
  );

  @override
  RmColors lerp(ThemeExtension<RmColors>? other, double t) => t < 0.5 || other is! RmColors ? this : other;
}

extension RmContext on BuildContext {
  RmColors get rm => Theme.of(this).extension<RmColors>() ?? RmColors.dark;
}

/// The theme round mode wraps itself in. The older harness panels placed inside it (skins, match board, team board)
/// pick up the dark colours through the colour scheme.
ThemeData roundModeTheme([RmColors c = RmColors.dark]) {
  final scheme = ColorScheme.dark(
    primary: c.score,
    onPrimary: c.onAccent,
    secondary: c.match,
    surface: c.surface,
    onSurface: c.text,
    error: c.bogey,
    primaryContainer: c.raised,
    onPrimaryContainer: c.text,
    secondaryContainer: c.raised,
    onSecondaryContainer: c.text,
    surfaceContainerHighest: c.raised,
    outline: c.line,
    outlineVariant: c.line,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.bg,
    canvasColor: c.bg,
    dividerColor: c.line,
    dividerTheme: DividerThemeData(color: c.line, thickness: 1),
    cardTheme: CardThemeData(color: c.surface, elevation: 0, margin: EdgeInsets.zero),
    textTheme: ThemeData.dark().textTheme.apply(bodyColor: c.text, displayColor: c.text),
    extensions: [c],
  );
}

/// A stable avatar colour for a player id.
Color avatarColorFor(String id, RmColors c) {
  final colors = [c.match, c.skins, c.team, c.score];
  return colors[id.codeUnits.fold<int>(0, (a, b) => a + b) % colors.length];
}
