import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

abstract final class Ui {
  static const radius = 12.0;
  static const target = 48.0;
  static const pagePadding = EdgeInsets.all(16);
}

/// Colours sampled from the BBSA Connect reference mockup.
abstract final class C {
  static const red = Color(0xFFE00F14);
  static const redText = Color(0xFFFF666A);
  static const greenOnPanel = Color(0xFF13753A);
  static const black = Color(0xFF000000);
  static const bg = Color(0xFF0B0C0E);
  static const surface = Color(0xFF181818);
  static const surface2 = Color(0xFF1E1E1E);
  static const border = Color(0xFF2A2A2A);
  static const panel = Color(0xFFF7F7F7);
  static const white = Color(0xFFFFFFFF);
  static const grey = Color(0xFF868686);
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
}) => GoogleFonts.roboto(
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: height ?? 1.3,
  letterSpacing: spacing,
  fontStyle: style,
);

ThemeData buildTheme() {
  final base = ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    scaffoldBackgroundColor: C.black,
    colorScheme: const ColorScheme.dark(
      primary: C.red,
      secondary: C.red,
      surface: C.surface,
      onPrimary: C.white,
      onSurface: C.white,
      error: C.redText,
    ),
    splashFactory: InkRipple.splashFactory,
  );
  return base.copyWith(
    textTheme: GoogleFonts.robotoTextTheme(base.textTheme)
        .apply(bodyColor: C.white, displayColor: C.white),
    inputDecorationTheme: const InputDecorationThemeData(
      floatingLabelBehavior: FloatingLabelBehavior.always,
      labelStyle: TextStyle(color: C.white),
      floatingLabelStyle: TextStyle(color: C.white),
    ),
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: const Size.square(Ui.target)),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: C.redText,
        minimumSize: const Size(0, Ui.target),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: C.white,
        minimumSize: const Size(0, Ui.target),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Ui.radius),
        ),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: C.black,
      foregroundColor: C.white,
      centerTitle: true,
      titleTextStyle: roboto(size: 20, weight: FontWeight.w600),
      scrolledUnderElevation: 0,
    ),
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
