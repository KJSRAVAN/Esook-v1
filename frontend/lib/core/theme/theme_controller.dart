import 'package:flutter/material.dart';

import '../constants/storage_keys.dart';
import '../storage/secure_storage.dart';

/// Persisted Dark/Light mode controller shared across the application root.
class ThemeController extends ChangeNotifier {
  final SecureStorage? _secureStorage;
  ThemeMode _themeMode;

  ThemeController({
    SecureStorage? secureStorage,
    ThemeMode initialThemeMode = ThemeMode.light,
  }) : _secureStorage = secureStorage,
       _themeMode = initialThemeMode;

  ThemeMode get themeMode => _themeMode;

  bool get isDarkMode => _themeMode == ThemeMode.dark;

  /// Restores persisted theme preference from local/secure storage.
  Future<void> load() async {
    final storage = _secureStorage;
    if (storage == null) return;

    try {
      final raw = await storage.read(key: StorageKeys.themeMode);
      final parsed = _parseThemeMode(raw);
      if (parsed != null && parsed != _themeMode) {
        _themeMode = parsed;
        notifyListeners();
      }
    } catch (_) {
      // Fall back cleanly to current theme mode when storage is unavailable.
    }
  }

  /// Updates theme immediately and persists selection for subsequent app launches.
  Future<void> setThemeMode(ThemeMode mode) async {
    final normalized =
        mode == ThemeMode.dark ? ThemeMode.dark : ThemeMode.light;
    if (_themeMode != normalized) {
      _themeMode = normalized;
      notifyListeners();
    }

    final storage = _secureStorage;
    if (storage == null) return;

    try {
      await storage.write(
        key: StorageKeys.themeMode,
        value: normalized == ThemeMode.dark ? 'dark' : 'light',
      );
    } catch (_) {
      // Keep updated in-memory theme even if persistence write fails.
    }
  }

  Future<void> toggleDarkMode(bool enabled) =>
      setThemeMode(enabled ? ThemeMode.dark : ThemeMode.light);

  static ThemeMode? _parseThemeMode(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == 'dark') return ThemeMode.dark;
    if (normalized == 'light') return ThemeMode.light;
    return null;
  }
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
