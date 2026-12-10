import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Colours sampled from the BBSA Connect reference mockup.
abstract final class C {
  static const red = Color(0xFFE00F14);
  static const black = Color(0xFF000000);
  static const panel = Color(0xFFF7F7F7);
  static const white = Color(0xFFFFFFFF);
  static const ink = Color(0xFF111111);
  static const inkSoft = Color(0xFF6E6E6E);
  static const divider = Color(0xFFE2E2E2);
  static const green = Color(0xFF1CCE61);
  static const amber = Color(0xFFF2A516);
  static const gold = Color(0xFFF6AF0A);
  static const silver = Color(0xFFADADAD);
  static const bronze = Color(0xFFD35F23);

  // Fixed colours for the existing Committee screen.
  static const surface = Color(0xFF171B22);
  static const surface2 = Color(0xFF1C2129);
  static const grey = Color(0xFFADB4BF);
}

class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.border,
    required this.text,
    required this.grey,
    required this.greyDark,
    required this.drawer,
  });

  static const dark = AppColors(
    bg: Color(0xFF0E1116),
    surface: C.surface,
    surface2: C.surface2,
    border: Color(0xFF2A2F37),
    text: C.white,
    grey: C.grey,
    greyDark: Color(0xFF5A5A5A),
    drawer: Color(0xFF0E0F11),
  );
  static const light = AppColors(
    bg: Color(0xFFF5F6F8),
    surface: C.white,
    surface2: C.white,
    border: Color(0xFFE3E5E8),
    text: Color(0xFF111418),
    grey: Color(0xFF5F6670),
    greyDark: Color(0xFF5F6670),
    drawer: C.white,
  );

  final Color bg, surface, surface2, border, text, grey, greyDark, drawer;

  @override
  AppColors copyWith({
    Color? bg,
    Color? surface,
    Color? surface2,
    Color? border,
    Color? text,
    Color? grey,
    Color? greyDark,
    Color? drawer,
  }) => AppColors(
    bg: bg ?? this.bg,
    surface: surface ?? this.surface,
    surface2: surface2 ?? this.surface2,
    border: border ?? this.border,
    text: text ?? this.text,
    grey: grey ?? this.grey,
    greyDark: greyDark ?? this.greyDark,
    drawer: drawer ?? this.drawer,
  );

  @override
  AppColors lerp(covariant AppColors? other, double t) => other == null
      ? this
      : AppColors(
          bg: Color.lerp(bg, other.bg, t)!,
          surface: Color.lerp(surface, other.surface, t)!,
          surface2: Color.lerp(surface2, other.surface2, t)!,
          border: Color.lerp(border, other.border, t)!,
          text: Color.lerp(text, other.text, t)!,
          grey: Color.lerp(grey, other.grey, t)!,
          greyDark: Color.lerp(greyDark, other.greyDark, t)!,
          drawer: Color.lerp(drawer, other.drawer, t)!,
        );
}

extension AppColorContext on BuildContext {
  AppColors get c => Theme.of(this).extension<AppColors>() ?? AppColors.dark;
  bool get isLight => Theme.of(this).brightness == Brightness.light;
  Color get errorTextColor => isLight ? _lightError : const Color(0xFFFF6B6B);

  SystemUiOverlayStyle get systemBars =>
      (isLight ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light)
          .copyWith(statusBarColor: Colors.transparent);
}

TextStyle roboto({
  double size = 14,
  FontWeight weight = FontWeight.w400,
  Color? color,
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

InputDecoration filledFieldDecoration(
  BuildContext context, {
  String? label,
  String? hint,
  String? errorText,
}) => _fields(context.c, label: label, hint: hint, errorText: errorText);

const _lightError = Color(0xFFB3261E);

InputDecoration _fields(
  AppColors colors, {
  String? label,
  String? hint,
  String? errorText,
}) => InputDecoration(
  labelText: label,
  errorText: errorText,
  hintText: hint,
  hintStyle: roboto(size: 14, color: colors.greyDark),
  labelStyle: roboto(size: 14, color: colors.grey),
  floatingLabelStyle: WidgetStateTextStyle.resolveWith(
    (s) => roboto(
      size: 14,
      color: s.contains(WidgetState.focused) ? C.red : colors.grey,
    ),
  ),
  filled: true,
  fillColor: colors.surface2,
  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: colors.border),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: colors.border),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: C.red, width: 1.2),
  ),
  errorStyle: roboto(size: 12.5, color: colors == AppColors.light ? _lightError : const Color(0xFFFF6B6B)),
);

ThemeData buildTheme({Brightness brightness = Brightness.dark}) {
  final light = brightness == Brightness.light;
  final colors = light ? AppColors.light : AppColors.dark;
  final fields = _fields(colors);
  final base = ThemeData(
    brightness: brightness,
    extensions: [colors],
    useMaterial3: true,
    scaffoldBackgroundColor: colors.bg,
    colorScheme: (light ? const ColorScheme.light() : const ColorScheme.dark())
        .copyWith(
          primary: C.red,
          secondary: C.red,
          surface: colors.surface,
          onPrimary: C.white,
          onSurface: colors.text,
          onSurfaceVariant: colors.grey,
          error: light ? _lightError : C.red,
        ),
    splashFactory: InkRipple.splashFactory,
  );
  return base.copyWith(
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
      },
    ),
    appBarTheme: AppBarTheme(
      centerTitle: true,
      systemOverlayStyle: light
          ? SystemUiOverlayStyle.dark
          : SystemUiOverlayStyle.light,
      backgroundColor: colors.bg,
      surfaceTintColor: Colors.transparent,
    ),
    cardTheme: light
        ? CardThemeData(
            color: colors.surface,
            elevation: 1.5,
            shadowColor: Colors.black26,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: colors.border),
            ),
          )
        : null,
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: fields.fillColor,
      border: fields.border,
      enabledBorder: light ? fields.enabledBorder : null,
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
    textTheme: base.textTheme.apply(
      bodyColor: colors.text,
      displayColor: colors.text,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: colors.surface2,
      contentTextStyle: roboto(size: 14, color: colors.text),
      behavior: SnackBarBehavior.floating,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: C.red),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surface,
      titleTextStyle: roboto(
        size: 18,
        weight: FontWeight.w700,
        color: colors.text,
      ),
      contentTextStyle: roboto(size: 14, color: colors.text),
    ),
  );
}
