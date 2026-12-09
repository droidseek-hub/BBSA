import 'package:material_ui/material_ui.dart';

/// Colours sampled from the BBSA Connect reference mockup.
abstract final class C {
  static const red = Color(0xFFE00F14);
  static const black = Color(0xFF000000);
  static const bg = Color(0xFF0E1116);
  static const surface = Color(0xFF171B22);
  static const surface2 = Color(0xFF1C2129);
  static const border = Color(0xFF2A2F37);
  static const panel = Color(0xFFF7F7F7);
  static const white = Color(0xFFFFFFFF);
  static const grey = Color(0xFFADB4BF);
  static const greyDark = Color(0xFF5A5A5A);
  static const ink = Color(0xFF111111);
  static const inkSoft = Color(0xFF6E6E6E);
  static const divider = Color(0xFFE2E2E2);
  static const green = Color(0xFF1CCE61);
  static const amber = Color(0xFFF2A516);
  static const gold = Color(0xFFF6AF0A);
  static const silver = Color(0xFFADADAD);
  static const bronze = Color(0xFFD35F23);
}

TextStyle roboto({
  double size = 14,
  FontWeight weight = FontWeight.w400,
  Color color = C.white,
  double? height,
  double? spacing,
  FontStyle? style,
}) => TextStyle(
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: height,
  letterSpacing: spacing,
  fontStyle: style,
);

InputDecoration filledFieldDecoration({
  String? label,
  String? hint,
  String? errorText,
}) => InputDecoration(
  labelText: label,
  errorText: errorText,
  hintText: hint,
  hintStyle: roboto(size: 14, color: C.greyDark),
  labelStyle: roboto(size: 14, color: C.grey),
  floatingLabelStyle: WidgetStateTextStyle.resolveWith(
    (s) => roboto(
      size: 14,
      color: s.contains(WidgetState.focused) ? C.red : C.grey,
    ),
  ),
  filled: true,
  fillColor: C.surface2,
  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: C.border),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: C.red, width: 1.2),
  ),
  errorStyle: roboto(size: 12.5, color: const Color(0xFFFF6B6B)),
);

ThemeData buildTheme() {
  final fields = filledFieldDecoration();
  final base = ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    scaffoldBackgroundColor: C.bg,
    colorScheme: const ColorScheme.dark(
      primary: C.red,
      secondary: C.red,
      surface: C.surface,
      onPrimary: C.white,
      onSurface: C.white,
      onSurfaceVariant: C.grey,
      error: C.red,
    ),
    splashFactory: InkRipple.splashFactory,
  );
  return base.copyWith(
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
      },
    ),
    appBarTheme: const AppBarTheme(
      centerTitle: true,
      backgroundColor: C.bg,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: fields.fillColor,
      border: fields.border,
      focusedBorder: fields.focusedBorder,
      contentPadding: fields.contentPadding,
      labelStyle: fields.labelStyle,
      hintStyle: fields.hintStyle,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textTheme: base.textTheme.apply(bodyColor: C.white, displayColor: C.white),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: C.surface2,
      contentTextStyle: roboto(size: 14),
      behavior: SnackBarBehavior.floating,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: C.red),
    dialogTheme: DialogThemeData(
      backgroundColor: C.surface,
      titleTextStyle: roboto(size: 18, weight: FontWeight.w700),
      contentTextStyle: roboto(size: 14, color: C.white),
    ),
  );
}
