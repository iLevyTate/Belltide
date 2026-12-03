import 'package:material_ui/material_ui.dart';

/// Deep sea teal: calm, readable in both light and dark mode.
const Color belltideSeed = Color(0xFF1F6F78);

/// The bell's gold from the logo, used for the accent (tertiary) colors.
const Color belltideGold = Color(0xFFF6B84B);

/// How long a message with an action (Undo, Restart) stays up. Flutter keeps
/// those until tapped unless they opt out, so each one sets `persist: false`.
const Duration actionSnackBarDuration = Duration(seconds: 5);

ThemeData belltideTheme(Brightness brightness) {
  final gold = ColorScheme.fromSeed(seedColor: belltideGold, brightness: brightness);
  final scheme = ColorScheme.fromSeed(seedColor: belltideSeed, brightness: brightness).copyWith(
    tertiary: gold.primary,
    onTertiary: gold.onPrimary,
    tertiaryContainer: gold.primaryContainer,
    onTertiaryContainer: gold.onPrimaryContainer,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 6),
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.symmetric(horizontal: 16)),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
    // Merged into the defaults. Countdowns read better a little lighter and tighter.
    textTheme: const TextTheme(
      displaySmall: TextStyle(fontWeight: FontWeight.w300, letterSpacing: -0.5),
      titleMedium: TextStyle(fontWeight: FontWeight.w600),
    ),
  );
}

/// Digits that keep their width, so countdowns don't jitter.
const List<FontFeature> tabularFigures = [FontFeature.tabularFigures()];
