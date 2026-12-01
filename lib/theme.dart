import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ui/arena.dart';

/// Red, black and gold: a Bengaluru-inspired palette ("Floodlit").
abstract final class Palette {
  static const red = Color(0xFFC8102E);
  static const redBright = Color(0xFFE8303A);
  static const redDeep = Color(0xFF6B0F16);
  static const black = Color(0xFF0B0B0D);
  static const charcoal = Color(0xFF1F1F22);
  static const gold = Color(0xFFD4AF37);
  static const goldLight = Color(0xFFF3D77A);
  static const goldDeep = Color(0xFFB08D1E);
  static const dayPaper = Color(0xFFF7F4F1);

  /// Gold "foil": used on the wordmark, milestones and results.
  static const foil = LinearGradient(
    colors: [Color(0xFFB8860B), goldLight, gold, Color(0xFFFFF1B8), goldDeep],
    stops: [0, .3, .5, .7, 1],
  );

  static const redGlow = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [redBright, Color(0xFF9E0B1F)],
  );

  static const goldFill = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [goldLight, gold, goldDeep],
  );
}

/// Display font for scores, numbers and headings (all caps by design).
const kDisplayFont = 'BebasNeue';
const kBodyFont = 'Inter';

/// Angular "chamfered" corners: two opposite corners cut, like a kit panel.
ShapeBorder chamfer([double cut = 14, BorderSide side = BorderSide.none]) =>
    BeveledRectangleBorder(
      side: side,
      borderRadius: BorderRadius.only(
        topRight: Radius.circular(cut),
        bottomLeft: Radius.circular(cut),
      ),
    );

OutlinedBorder chamferOutlined([double cut = 10]) => BeveledRectangleBorder(
  borderRadius: BorderRadius.only(
    topRight: Radius.circular(cut),
    bottomLeft: Radius.circular(cut),
  ),
);

TextTheme _textTheme(Color on, Color muted) {
  TextStyle display(double size, {double spacing = 1}) => TextStyle(
    fontFamily: kDisplayFont,
    fontSize: size,
    height: 1.0,
    letterSpacing: spacing,
    color: on,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
  TextStyle body(double size, FontWeight w, {Color? c, double spacing = 0}) =>
      TextStyle(
        fontFamily: kBodyFont,
        fontSize: size,
        fontWeight: w,
        letterSpacing: spacing,
        color: c ?? on,
      );
  return TextTheme(
    displayLarge: display(96, spacing: 1.5),
    displayMedium: display(72, spacing: 1.5),
    displaySmall: display(52, spacing: 1.2),
    headlineLarge: display(40),
    headlineMedium: display(34),
    headlineSmall: display(28),
    titleLarge: display(26, spacing: 1.2),
    titleMedium: display(21, spacing: 1),
    titleSmall: body(14, FontWeight.w600, spacing: .1),
    bodyLarge: body(16, FontWeight.w500),
    bodyMedium: body(14, FontWeight.w400),
    bodySmall: body(12.5, FontWeight.w400, c: muted),
    labelLarge: body(14, FontWeight.w600, spacing: .2),
    labelMedium: body(12, FontWeight.w600, spacing: .3),
    labelSmall: body(11, FontWeight.w600, spacing: .5),
  );
}

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final base = ColorScheme.fromSeed(
    seedColor: Palette.red,
    brightness: brightness,
    dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
  );
  final scheme = dark
      ? base.copyWith(
          primary: Palette.redBright,
          onPrimary: Colors.white,
          primaryContainer: Palette.redDeep,
          onPrimaryContainer: const Color(0xFFFFDAD9),
          secondary: const Color(0xFF34343B),
          onSecondary: Colors.white,
          secondaryContainer: const Color(0xFF3A3120),
          onSecondaryContainer: const Color(0xFFF3DFA2),
          tertiary: Palette.gold,
          onTertiary: Colors.black,
          tertiaryContainer: const Color(0xFF4A3B0C),
          onTertiaryContainer: const Color(0xFFFFE08A),
          error: const Color(0xFFFF4D4D),
          onError: Colors.black,
          surface: Palette.black,
          onSurface: const Color(0xFFF1F1F1),
          onSurfaceVariant: const Color(0xFFB9B4B4),
          outline: const Color(0xFF5A5558),
          outlineVariant: const Color(0xFF2E2B2D),
          surfaceContainerLowest: Colors.black,
          surfaceContainerLow: const Color(0xFF131316),
          surfaceContainer: const Color(0xFF18181C),
          surfaceContainerHigh: const Color(0xFF202025),
          surfaceContainerHighest: const Color(0xFF2A2A30),
        )
      : base.copyWith(
          primary: Palette.red,
          onPrimary: Colors.white,
          primaryContainer: const Color(0xFFFFDAD9),
          onPrimaryContainer: const Color(0xFF410006),
          secondary: Palette.charcoal,
          onSecondary: Colors.white,
          secondaryContainer: const Color(0xFFF3E6C4),
          onSecondaryContainer: const Color(0xFF3D3000),
          tertiary: Palette.goldDeep,
          onTertiary: Colors.black,
          tertiaryContainer: const Color(0xFFFFE8A3),
          onTertiaryContainer: const Color(0xFF2A2000),
          surface: Palette.dayPaper,
          surfaceContainerLowest: Colors.white,
          surfaceContainerLow: const Color(0xFFFFFFFF),
          surfaceContainer: const Color(0xFFFFFFFF),
          surfaceContainerHigh: const Color(0xFFF1ECE9),
          surfaceContainerHighest: const Color(0xFFE9E2DE),
        );

  final text = _textTheme(scheme.onSurface, scheme.onSurfaceVariant);
  final barColor = dark ? const Color(0xE60B0B0D) : Palette.red;

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: kBodyFont,
    textTheme: text,
    // Every page paints the floodlit arena behind it (see ArenaPageTransitions).
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: scheme.surface,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: ArenaPageTransitions(),
        TargetPlatform.iOS: ArenaPageTransitions(),
        TargetPlatform.macOS: ArenaPageTransitions(),
        TargetPlatform.linux: ArenaPageTransitions(),
        TargetPlatform.windows: ArenaPageTransitions(),
        TargetPlatform.fuchsia: ArenaPageTransitions(),
      },
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: barColor,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge?.copyWith(
        color: Colors.white,
        fontSize: 28,
      ),
      systemOverlayStyle: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarContrastEnforced: true,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: dark ? const Color(0xF0151518) : Colors.white,
      surfaceTintColor: Colors.transparent,
      margin: const EdgeInsets.symmetric(vertical: 5),
      shape: chamfer(
        14,
        BorderSide(
          color: dark ? const Color(0xFF2C292B) : const Color(0xFFE6DEDA),
        ),
      ),
      clipBehavior: Clip.antiAlias,
    ),
    listTileTheme: ListTileThemeData(
      iconColor: scheme.primary,
      titleTextStyle: text.bodyLarge,
      subtitleTextStyle: text.bodySmall,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: chamferOutlined(),
        minimumSize: const Size(0, 48),
        textStyle: text.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: chamferOutlined(),
        minimumSize: const Size(0, 48),
        side: BorderSide(color: scheme.outline),
        textStyle: text.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(textStyle: text.labelLarge),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        shape: chamferOutlined(8),
        selectedBackgroundColor: scheme.primary,
        selectedForegroundColor: scheme.onPrimary,
        textStyle: text.labelLarge,
      ),
    ),
    chipTheme: ChipThemeData(
      shape: chamferOutlined(8),
      labelStyle: text.labelLarge,
      side: BorderSide(color: scheme.outlineVariant),
      selectedColor: scheme.primary,
      secondarySelectedColor: scheme.primary,
      checkmarkColor: scheme.onPrimary,
      secondaryLabelStyle: text.labelLarge?.copyWith(color: scheme.onPrimary),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(4),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(4),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(4),
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: dark ? const Color(0xFF141417) : Colors.white,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: Palette.gold,
      shape: const BeveledRectangleBorder(
        borderRadius: BorderRadius.only(topRight: Radius.circular(28)),
      ),
      showDragHandle: true,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: dark ? const Color(0xFF17171B) : Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: chamfer(18),
      titleTextStyle: text.headlineSmall,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: chamfer(10),
      backgroundColor: dark ? const Color(0xFF26262C) : Palette.charcoal,
      contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: Colors.white,
      unselectedLabelColor: const Color(0xB3FFFFFF),
      labelStyle: text.titleMedium?.copyWith(color: Colors.white, fontSize: 19),
      unselectedLabelStyle: text.titleMedium?.copyWith(fontSize: 19),
      indicatorColor: Palette.gold,
      indicator: const UnderlineTabIndicator(
        borderSide: BorderSide(color: Palette.gold, width: 3),
      ),
      dividerColor: Colors.transparent,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: Palette.gold,
      foregroundColor: Colors.black,
      shape: chamferOutlined(14),
      extendedTextStyle: text.titleMedium?.copyWith(
        color: Colors.black,
        letterSpacing: 1.5,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.surfaceContainerHighest,
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant),
  );
}

/// Dark by default; Light ("day match") or follow the phone, remembered.
class ThemeController extends ChangeNotifier {
  static const _key = 'ui.themeMode';
  ThemeMode mode = ThemeMode.dark;

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      mode =
          ThemeMode.values
              .where((m) => m.name == p.getString(_key))
              .firstOrNull ??
          ThemeMode.dark;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> set(ThemeMode m) async {
    mode = m;
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, m.name);
    } catch (_) {}
  }
}
