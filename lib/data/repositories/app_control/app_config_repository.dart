import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/app_control/models/app_config.dart';
import '../supabase_client.dart';

final appConfigRepositoryProvider = Provider<AppConfigRepository>(
  (ref) => AppConfigRepository(ref.watch(supabaseClientProvider)),
);

/// -- Settings from Administration that every app reads (also before signing in).
class AppConfigRepository {
  AppConfigRepository(this._supabase);

  final SupabaseClient _supabase;

  Future<AppConfig> fetchConfig() async {
    final json = await _supabase.rpc('get_app_config');
    return AppConfig.fromJson((json as Map).cast<String, dynamic>());
  }
}
