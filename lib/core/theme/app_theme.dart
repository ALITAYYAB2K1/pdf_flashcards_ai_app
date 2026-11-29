import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The complete Folio tonal palette.
///
/// Every colour in the app must come from this extension. The system is a
/// strict two-colour family: Warm Sepia Paper neutrals plus Botanical Sage
/// Green tonal shades. No tertiary, warning or destructive hues exist.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.bgPrimary,
    required this.surfaceCard,
    required this.surfaceElevated,
    required this.borderHairline,
    required this.inkPrimary,
    required this.inkSecondary,
    required this.accentPrimary,
    required this.accentDeep,
    required this.accentTint,
    required this.accentOnTint,
  });

  /// Scaffold background — warm cream paper.
  final Color bgPrimary;

  /// Flashcards, deck cards and sheets.
  final Color surfaceCard;

  /// Input fields, inactive chips and segmented tracks.
  final Color surfaceElevated;

  /// 1px borders and dividers.
  final Color borderHairline;

  /// Headings and card questions.
  final Color inkPrimary;

  /// Subtitles, page numbers and helper text.
  final Color inkSecondary;

  /// Primary buttons, active tabs and progress fills.
  final Color accentPrimary;

  /// Pressed states and the "Easy" rating emphasis.
  final Color accentDeep;

  /// Due badges, topic tags and selected chip fills.
  final Color accentTint;

  /// Text inside [accentTint] pills.
  final Color accentOnTint;

  /// Text/icon colour placed on a solid [accentPrimary] fill.
  ///
  /// UI.md specifies `#FBF6EC` in light mode and `#141311` in dark mode,
  /// which are exactly [bgPrimary] in each mode.
  Color get onAccent => bgPrimary;

  static const AppColors light = AppColors(
    bgPrimary: Color(0xFFFBF6EC),
    surfaceCard: Color(0xFFF3ECE0),
    surfaceElevated: Color(0xFFEAE1D2),
    borderHairline: Color(0xFFDCD2C0),
    inkPrimary: Color(0xFF1F1D1A),
    inkSecondary: Color(0xFF5C574F),
    accentPrimary: Color(0xFF2F6B55),
    accentDeep: Color(0xFF214E3E),
    accentTint: Color(0xFFDCEBE4),
    accentOnTint: Color(0xFF255745),
  );

  static const AppColors dark = AppColors(
    bgPrimary: Color(0xFF141311),
    surfaceCard: Color(0xFF1E1C19),
    surfaceElevated: Color(0xFF282521),
    borderHairline: Color(0xFF36322D),
    inkPrimary: Color(0xFFEDE8DF),
    inkSecondary: Color(0xFFA39D92),
    accentPrimary: Color(0xFF78B89E),
    accentDeep: Color(0xFF96CEB7),
    accentTint: Color(0xFF1E332B),
    accentOnTint: Color(0xFFA7D7C3),
  );

  @override
  AppColors copyWith({
    Color? bgPrimary,
    Color? surfaceCard,
    Color? surfaceElevated,
    Color? borderHairline,
    Color? inkPrimary,
    Color? inkSecondary,
    Color? accentPrimary,
    Color? accentDeep,
    Color? accentTint,
    Color? accentOnTint,
  }) {
    return AppColors(
      bgPrimary: bgPrimary ?? this.bgPrimary,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      borderHairline: borderHairline ?? this.borderHairline,
      inkPrimary: inkPrimary ?? this.inkPrimary,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      accentPrimary: accentPrimary ?? this.accentPrimary,
      accentDeep: accentDeep ?? this.accentDeep,
      accentTint: accentTint ?? this.accentTint,
      accentOnTint: accentOnTint ?? this.accentOnTint,
    );
  }

  @override
  AppColors lerp(covariant ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) {
      return this;
    }
    return AppColors(
      bgPrimary: Color.lerp(bgPrimary, other.bgPrimary, t)!,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      borderHairline: Color.lerp(borderHairline, other.borderHairline, t)!,
      inkPrimary: Color.lerp(inkPrimary, other.inkPrimary, t)!,
      inkSecondary: Color.lerp(inkSecondary, other.inkSecondary, t)!,
      accentPrimary: Color.lerp(accentPrimary, other.accentPrimary, t)!,
      accentDeep: Color.lerp(accentDeep, other.accentDeep, t)!,
      accentTint: Color.lerp(accentTint, other.accentTint, t)!,
      accentOnTint: Color.lerp(accentOnTint, other.accentOnTint, t)!,
    );
  }
}

/// Convenience access to the tonal palette from any widget.
extension AppColorsContext on BuildContext {
  AppColors get colors =>
      Theme.of(this).extension<AppColors>() ?? AppColors.light;
}

/// Builds the two — and only two — [ThemeData] variants of Folio.
abstract final class AppTheme {
  /// Generic serif family resolved by Android to Noto Serif. No font assets
  /// are bundled; the app stays lean and fully offline.
  static const String serifFamily = 'serif';

  static const double cardRadius = 16;
  static const double controlRadius = 8;
  static const double pillRadius = 999;

  static ThemeData get light => _build(AppColors.light, Brightness.light);

  static ThemeData get dark => _build(AppColors.dark, Brightness.dark);

  static ThemeData _build(AppColors c, Brightness brightness) {
    final ColorScheme scheme = ColorScheme(
      brightness: brightness,
      primary: c.accentPrimary,
      onPrimary: c.onAccent,
      primaryContainer: c.accentTint,
      onPrimaryContainer: c.accentOnTint,
      secondary: c.accentDeep,
      onSecondary: c.onAccent,
      secondaryContainer: c.accentTint,
      onSecondaryContainer: c.accentOnTint,
      tertiary: c.accentDeep,
      onTertiary: c.onAccent,
      tertiaryContainer: c.accentTint,
      onTertiaryContainer: c.accentOnTint,
      error: c.inkPrimary,
      onError: c.bgPrimary,
      errorContainer: c.surfaceElevated,
      onErrorContainer: c.inkPrimary,
      surface: c.bgPrimary,
      onSurface: c.inkPrimary,
      surfaceDim: c.surfaceElevated,
      surfaceBright: c.surfaceCard,
      surfaceContainerLowest: c.bgPrimary,
      surfaceContainerLow: c.surfaceCard,
      surfaceContainer: c.surfaceCard,
      surfaceContainerHigh: c.surfaceElevated,
      surfaceContainerHighest: c.borderHairline,
      onSurfaceVariant: c.inkSecondary,
      outline: c.borderHairline,
      outlineVariant: c.borderHairline,
      shadow: const Color(0x00000000),
      scrim: c.bgPrimary.withValues(alpha: 0.8),
      inverseSurface: c.inkPrimary,
      onInverseSurface: c.bgPrimary,
      inversePrimary: c.accentDeep,
      surfaceTint: const Color(0x00000000),
    );

    final TextTheme textTheme = _textTheme(c);

    return ThemeData(
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.bgPrimary,
      canvasColor: c.bgPrimary,
      textTheme: textTheme,
      primaryTextTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[c],
      appBarTheme: AppBarTheme(
        backgroundColor: c.bgPrimary,
        foregroundColor: c.inkPrimary,
        surfaceTintColor: const Color(0x00000000),
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.headlineMedium,
      ),
      cardTheme: CardThemeData(
        color: c.surfaceCard,
        surfaceTintColor: const Color(0x00000000),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: BorderSide(color: c.borderHairline),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: c.borderHairline,
        thickness: 1,
        space: 1,
      ),
      iconTheme: IconThemeData(color: c.inkSecondary, size: 22),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.accentPrimary,
          foregroundColor: c.onAccent,
          disabledBackgroundColor: c.surfaceElevated,
          disabledForegroundColor: c.inkSecondary,
          elevation: 0,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          textStyle: textTheme.labelLarge,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(controlRadius),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.accentPrimary,
          textStyle: textTheme.labelMedium,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(controlRadius),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.inkPrimary,
          side: BorderSide(color: c.borderHairline),
          textStyle: textTheme.labelLarge,
          minimumSize: const Size(0, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(controlRadius),
          ),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.accentPrimary,
        linearTrackColor: c.surfaceElevated,
        circularTrackColor: c.surfaceElevated,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.surfaceElevated,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: c.inkPrimary),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.borderHairline),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surfaceCard,
        modalBackgroundColor: c.surfaceCard,
        surfaceTintColor: const Color(0x00000000),
        elevation: 0,
        modalElevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.accentPrimary,
        selectionColor: c.accentTint,
        selectionHandleColor: c.accentPrimary,
      ),
      splashColor: c.accentTint.withValues(alpha: 0.4),
      highlightColor: c.accentTint.withValues(alpha: 0.2),
    );
  }

  static TextTheme _textTheme(AppColors c) {
    TextStyle serif(
      double size,
      double height,
      FontWeight weight, {
      double letterSpacing = 0,
    }) {
      return TextStyle(
        fontFamily: serifFamily,
        fontSize: size,
        height: height,
        fontWeight: weight,
        letterSpacing: letterSpacing,
        color: c.inkPrimary,
      );
    }

    return TextTheme(
      displayLarge: serif(40, 1.2, FontWeight.w400, letterSpacing: -0.8),
      displayMedium: serif(34, 1.2, FontWeight.w400, letterSpacing: -0.5),
      displaySmall: serif(30, 1.25, FontWeight.w400, letterSpacing: -0.4),
      headlineLarge: serif(32, 1.25, FontWeight.w400, letterSpacing: -0.32),
      headlineMedium: serif(22, 1.36, FontWeight.w500, letterSpacing: -0.11),
      headlineSmall: serif(18, 1.44, FontWeight.w500),
      titleLarge: serif(20, 1.35, FontWeight.w500),
      titleMedium: TextStyle(
        fontSize: 16,
        height: 1.4,
        fontWeight: FontWeight.w600,
        color: c.inkPrimary,
      ),
      titleSmall: TextStyle(
        fontSize: 14,
        height: 1.4,
        fontWeight: FontWeight.w600,
        color: c.inkPrimary,
      ),
      bodyLarge: TextStyle(
        fontSize: 16,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: c.inkPrimary,
      ),
      bodyMedium: TextStyle(
        fontSize: 15,
        height: 1.5,
        fontWeight: FontWeight.w400,
        color: c.inkPrimary,
      ),
      bodySmall: TextStyle(
        fontSize: 13,
        height: 1.54,
        fontWeight: FontWeight.w400,
        color: c.inkSecondary,
      ),
      labelLarge: TextStyle(
        fontSize: 14,
        height: 1.43,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.14,
        color: c.inkPrimary,
      ),
      labelMedium: TextStyle(
        fontSize: 12,
        height: 1.33,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.24,
        color: c.inkSecondary,
      ),
      labelSmall: TextStyle(
        fontSize: 10,
        height: 1.4,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.4,
        color: c.inkSecondary,
      ),
    );
  }
}

/// Light / dark mode for the whole app.
///
/// Folio boots in Paper (light) mode, matching the Stitch default, and the
/// header toggle flips it to Archive (dark).
final NotifierProvider<ThemeModeController, ThemeMode> themeModeProvider =
    NotifierProvider<ThemeModeController, ThemeMode>(ThemeModeController.new);

class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.light;

  bool get isDark => state == ThemeMode.dark;

  void toggle() {
    state = isDark ? ThemeMode.light : ThemeMode.dark;
  }

  void set(ThemeMode mode) {
    state = mode;
  }
}
