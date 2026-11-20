import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'utils/constants/api_constants.dart';
import 'utils/local_storage/storage_utility.dart';

/// -------- Entry point of Flutter App --------.
Future<void> main() async {
  /// Widgets Binding
  WidgetsFlutterBinding.ensureInitialized();

  /// Local storage (remembers the theme)
  final localStorage = await SharedPreferences.getInstance();

  /// Initialize Supabase (URL + publishable key only; secrets stay on the backend)
  await Supabase.initialize(url: XApiConstants.supabaseUrl, publishableKey: XApiConstants.supabasePublishableKey);

  runApp(ProviderScope(overrides: [localStorageProvider.overrideWithValue(localStorage)], child: const App()));
}
