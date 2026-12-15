import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_calendar/core/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('three presets expose distinct surfaces and expected brightness', () {
    final cloud = AppTheme.data(AppThemePreset.cloudWhite);
    final ink = AppTheme.data(AppThemePreset.inkBlack);
    final rock = AppTheme.data(AppThemePreset.rockGray);

    expect(cloud.colorScheme.brightness, Brightness.light);
    expect(ink.colorScheme.brightness, Brightness.dark);
    expect(rock.colorScheme.brightness, Brightness.light);
    expect(
      {
        cloud.colorScheme.surface,
        ink.colorScheme.surface,
        rock.colorScheme.surface
      }.length,
      3,
    );
  });

  test('theme selection is persisted', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container
        .read(themeControllerProvider.notifier)
        .setPreset(AppThemePreset.rockGray);

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('windows_theme_preset'),
        AppThemePreset.rockGray.name);
  });
}
