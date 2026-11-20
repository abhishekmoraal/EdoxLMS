import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../utils/local_storage/storage_utility.dart';

final themeControllerProvider = NotifierProvider<ThemeController, ThemeMode>(ThemeController.new);

/// -- Light / dark / system theme, remembered on this device.
class ThemeController extends Notifier<ThemeMode> {
  static const _storageKey = 'theme_mode';

  @override
  ThemeMode build() {
    final saved = ref.watch(localStorageProvider).getString(_storageKey);
    return ThemeMode.values.firstWhere((mode) => mode.name == saved, orElse: () => ThemeMode.system);
  }

  Future<void> changeTheme(ThemeMode mode) async {
    state = mode;
    await ref.read(localStorageProvider).setString(_storageKey, mode.name);
  }
}
