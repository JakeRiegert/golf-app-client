import 'package:flutter/material.dart';

import '../round_mode/rm_theme.dart';

// The look of everything around the round: the tournaments home, making a tournament, and setting one up. It is round
// mode's dark theme plus the parts round mode never needed (text fields, big buttons, sheets, dialogs), so the whole app
// reads as one. Older harness panels placed inside it pick these up too.
ThemeData setupTheme([RmColors c = RmColors.dark]) {
  final base = roundModeTheme(c);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
  const big = TextStyle(fontSize: 17, fontWeight: FontWeight.w800);
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: color, width: width));
  return base.copyWith(
    appBarTheme: AppBarTheme(
      backgroundColor: c.bg,
      foregroundColor: c.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(color: c.text, fontSize: 17, fontWeight: FontWeight.w800),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.score,
        foregroundColor: c.onAccent,
        disabledBackgroundColor: c.raised,
        disabledForegroundColor: c.muted,
        minimumSize: const Size(64, 54),
        shape: shape,
        textStyle: big,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.text,
        minimumSize: const Size(64, 54),
        side: BorderSide(color: c.line),
        shape: shape,
        textStyle: big,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: c.score, textStyle: const TextStyle(fontWeight: FontWeight.w800)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surface,
      labelStyle: TextStyle(color: c.muted),
      floatingLabelStyle: TextStyle(color: c.score, fontWeight: FontWeight.w700),
      hintStyle: TextStyle(color: c.muted),
      border: border(c.line),
      enabledBorder: border(c.line),
      focusedBorder: border(c.score, 2),
      errorBorder: border(c.bogey),
      focusedErrorBorder: border(c.bogey, 2),
    ),
    dialogTheme: DialogThemeData(backgroundColor: c.surface, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      showDragHandle: true,
      dragHandleColor: c.line,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    ),
    snackBarTheme: SnackBarThemeData(backgroundColor: c.raised, contentTextStyle: TextStyle(color: c.text), behavior: SnackBarBehavior.floating),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.onAccent : c.text),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.score : c.raised),
      trackOutlineColor: WidgetStatePropertyAll(c.line),
    ),
  );
}
