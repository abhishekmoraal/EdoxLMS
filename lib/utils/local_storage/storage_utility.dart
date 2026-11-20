import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// -- Device storage. Overridden in main.dart (and in tests) with a loaded [SharedPreferences].
final localStorageProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('localStorageProvider is not overridden'),
);
