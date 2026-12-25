import 'package:flutter/material.dart';

import '../storage/secure_storage.dart';

/// Light-only theme controller retained for backward constructor compatibility.
class ThemeController extends ChangeNotifier {
  ThemeController({
    SecureStorage? secureStorage,
    ThemeMode initialThemeMode = ThemeMode.light,
  });

  ThemeMode get themeMode => ThemeMode.light;

  bool get isDarkMode => false;

  Future<void> load() async {}

  Future<void> setThemeMode(ThemeMode mode) async {}

  Future<void> toggleDarkMode(bool enabled) async {}
}

/// Inherited notifier exposing [ThemeController] throughout the widget tree.
class ThemeScope extends InheritedNotifier<ThemeController> {
  const ThemeScope({
    super.key,
    required ThemeController controller,
    required super.child,
  }) : super(notifier: controller);

  static ThemeController? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ThemeScope>()?.notifier;
  }

  static ThemeController of(BuildContext context) {
    final controller = maybeOf(context);
    if (controller == null) {
      throw StateError('No ThemeScope found in widget tree.');
    }
    return controller;
  }
}
