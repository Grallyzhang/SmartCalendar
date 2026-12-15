import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppThemePreset { cloudWhite, inkBlack, rockGray }

extension AppThemePresetLabel on AppThemePreset {
  String get label => switch (this) {
        AppThemePreset.cloudWhite => '云白',
        AppThemePreset.inkBlack => '墨黑',
        AppThemePreset.rockGray => '岩灰',
      };

  IconData get icon => switch (this) {
        AppThemePreset.cloudWhite => Icons.light_mode_outlined,
        AppThemePreset.inkBlack => Icons.dark_mode_outlined,
        AppThemePreset.rockGray => Icons.contrast_outlined,
      };
}

final themeControllerProvider =
    NotifierProvider<ThemeController, AppThemePreset>(
  ThemeController.new,
);

class ThemeController extends Notifier<AppThemePreset> {
  static const _preferenceKey = 'windows_theme_preset';

  @override
  AppThemePreset build() {
    Future.microtask(_restore);
    return AppThemePreset.cloudWhite;
  }

  Future<void> _restore() async {
    final preferences = await SharedPreferences.getInstance();
    final saved = preferences.getString(_preferenceKey);
    if (saved == null) return;
    for (final preset in AppThemePreset.values) {
      if (preset.name == saved) state = preset;
    }
  }

  Future<void> setPreset(AppThemePreset preset) async {
    if (state == preset) return;
    state = preset;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_preferenceKey, preset.name);
  }
}

abstract final class AppTheme {
  static ThemeData data(AppThemePreset preset) {
    final brightness =
        preset == AppThemePreset.inkBlack ? Brightness.dark : Brightness.light;
    final seed = switch (preset) {
      AppThemePreset.cloudWhite => const Color(0xFF5267D8),
      AppThemePreset.inkBlack => const Color(0xFF93A2FF),
      AppThemePreset.rockGray => const Color(0xFF536679),
    };
    final surface = switch (preset) {
      AppThemePreset.cloudWhite => const Color(0xFFF7F8FC),
      AppThemePreset.inkBlack => const Color(0xFF14161B),
      AppThemePreset.rockGray => const Color(0xFFF0F1F3),
    };
    final scheme =
        ColorScheme.fromSeed(seedColor: seed, brightness: brightness).copyWith(
      surface: surface,
      surfaceContainerLowest: brightness == Brightness.dark
          ? const Color(0xFF101216)
          : const Color(0xFFFFFFFF),
      surfaceContainerLow: brightness == Brightness.dark
          ? const Color(0xFF1A1D23)
          : const Color(0xFFF4F5F8),
      surfaceContainer: brightness == Brightness.dark
          ? const Color(0xFF20232B)
          : const Color(0xFFFFFFFF),
      surfaceContainerHigh: brightness == Brightness.dark
          ? const Color(0xFF272B34)
          : const Color(0xFFF1F2F6),
      surfaceContainerHighest: brightness == Brightness.dark
          ? const Color(0xFF303541)
          : const Color(0xFFE8EAF0),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        elevation: 0,
        centerTitle: false,
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w600,
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        indicatorColor: scheme.primaryContainer,
        selectedIconTheme: IconThemeData(color: scheme.onPrimaryContainer),
        selectedLabelTextStyle: TextStyle(
          color: scheme.onSurface,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelTextStyle: TextStyle(color: scheme.onSurfaceVariant),
        useIndicator: true,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        indicatorColor: scheme.primaryContainer,
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.65),
        space: 1,
        thickness: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide:
              BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.65)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.primary, width: 1.4),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(color: scheme.onInverseSurface),
      ),
    );
  }
}
