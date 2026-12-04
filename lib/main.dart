import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'utils/constants/api_constants.dart';
import 'utils/guest/guest.dart';
import 'utils/local_storage/storage_utility.dart';

/// -------- Entry point of Flutter App --------.
Future<void> main() async {
  /// Widgets Binding
  WidgetsFlutterBinding.ensureInitialized();

  /// Guest mode: a save that nobody caught still opens "Create your account to do this".
  final flutterOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    if (XGuest.isGuestError(details.exception)) return XGuest.requestAccount();
    flutterOnError?.call(details);
  };
  final platformOnError = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stack) {
    if (XGuest.isGuestError(error)) {
      XGuest.requestAccount();
      return true;
    }
    return platformOnError?.call(error, stack) ?? false;
  };

  /// Local storage (remembers the theme)
  final localStorage = await SharedPreferences.getInstance();

  /// Initialize Supabase (URL + publishable key only; secrets stay on the backend)
  await Supabase.initialize(url: XApiConstants.supabaseUrl, publishableKey: XApiConstants.supabasePublishableKey);

  runApp(ProviderScope(overrides: [localStorageProvider.overrideWithValue(localStorage)], child: const App()));
}
