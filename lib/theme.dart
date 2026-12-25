import 'package:material_ui/material_ui.dart';

/// Colours from docs/design.md.
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.background,
    required this.surface,
    required this.canvas,
    required this.ink,
    required this.muted,
    required this.line,
    required this.primary,
    required this.onPrimary,
    required this.tint,
    required this.danger,
  });

  final Color background, surface, canvas, ink, muted, line, primary, onPrimary, tint, danger;

  static const light = AppColors(
    background: Color(0xFFEEF2F1),
    surface: Color(0xFFFFFFFF),
    canvas: Color(0xFFDDE4E2),
    ink: Color(0xFF12211F),
    muted: Color(0xFF4B5C59),
    line: Color(0xFFD3DCDA),
    primary: Color(0xFF0B5D57),
    onPrimary: Color(0xFFFFFFFF),
    tint: Color(0xFFDCEBE8),
    danger: Color(0xFFA3271B),
  );

  static const dark = AppColors(
    background: Color(0xFF191919),
    surface: Color(0xFF242424),
    canvas: Color(0xFF191919),
    ink: Color(0xFFECECEC),
    muted: Color(0xFFB3B3B3),
    line: Color(0xFF3D3D3D),
    primary: Color(0xFF6CC7BC),
    onPrimary: Color(0xFF191919),
    tint: Color(0xFF1F413C),
    danger: Color(0xFFFF9D91),
  );

  /// Marks page edges over a photo, in both themes.
  static const highlight = Color(0xFFF5B82E);

  static AppColors of(BuildContext context) => Theme.of(context).extension<AppColors>()!;

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) => t < 0.5 || other == null ? this : other;
}

/// Width at which the phone layout becomes the tablet layout.
const double tabletWidth = 600;

ThemeData buildTheme(Brightness brightness) {
  final c = brightness == Brightness.light ? AppColors.light : AppColors.dark;
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF0B5D57), brightness: brightness).copyWith(
    primary: c.primary,
    onPrimary: c.onPrimary,
    primaryContainer: c.tint,
    secondaryContainer: c.tint,
    onSecondaryContainer: c.primary,
    surface: c.background,
    onSurface: c.ink,
    onSurfaceVariant: c.muted,
    surfaceContainerLow: c.surface,
    surfaceContainer: c.surface,
    surfaceContainerHigh: c.surface,
    outline: c.muted,
    outlineVariant: c.line,
    error: c.danger,
  );
  final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  const label = TextStyle(fontFamily: 'HankenGrotesk', fontSize: 16, fontWeight: FontWeight.w600);
  return ThemeData(
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: 'HankenGrotesk',
    fontFamilyFallback: const ['Noto Sans Sinhala', 'Nirmala UI', 'Iskoola Pota'],
    scaffoldBackgroundColor: c.background,
    extensions: [c],
    appBarTheme: AppBarTheme(
      backgroundColor: c.surface,
      foregroundColor: c.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      shape: Border(bottom: BorderSide(color: c.line)),
    ),
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(64, 48), shape: rounded, textStyle: label),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: rounded,
        side: BorderSide(color: c.line),
        backgroundColor: c.surface,
        textStyle: label,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(64, 48), textStyle: label),
    ),
    navigationBarTheme: NavigationBarThemeData(backgroundColor: c.surface, indicatorColor: c.tint),
    navigationRailTheme: NavigationRailThemeData(backgroundColor: c.surface, indicatorColor: c.tint),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surface,
      hintStyle: TextStyle(color: c.muted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.line),
      ),
    ),
  );
}
