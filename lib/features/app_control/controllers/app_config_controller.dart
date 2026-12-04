import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../data/repositories/app_control/app_config_repository.dart';
import '../models/app_config.dart';

/// -- Administration settings (maintenance, minimum versions, payment modes, support contact ...).
/// Reloaded when the app comes back to the front and every 2 minutes while it is open (so maintenance mode reaches
/// open apps and web pages too), so changes apply without an app release.
final appConfigProvider = FutureProvider<AppConfig>((ref) async {
  final timer = Timer(const Duration(minutes: 2), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  try {
    return await ref.watch(appConfigRepositoryProvider).fetchConfig();
  } catch (_) {
    return AppConfig.fallback; // offline: never lock the app because the settings could not load
  }
});

/// -- The installed app version ("1.0.0"); null when it cannot be read (then no update is forced).
final appVersionProvider = FutureProvider<String?>((ref) async {
  try {
    return (await PackageInfo.fromPlatform()).version;
  } catch (_) {
    return null;
  }
});

/// -- True when this Android / iOS app is older than the minimum version set by Administration.
final updateRequiredProvider = Provider<bool>((ref) {
  if (!XPlatform.isMobileApp) return false;
  final config = ref.watch(appConfigProvider).value;
  final version = ref.watch(appVersionProvider).value;
  if (config == null || version == null) return false;
  return XVersion.mustUpdate(version, config.minVersionFor(XPlatform.current));
});
