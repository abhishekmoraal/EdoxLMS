import 'package:edoxlms/data/repositories/authentication/authentication_repository.dart';
import 'package:edoxlms/data/repositories/supabase_client.dart';
import 'package:edoxlms/utils/local_storage/storage_utility.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A Supabase client that never connects (no session, no auto refresh).
SupabaseClient testSupabaseClient() => SupabaseClient(
  'http://localhost:54321',
  'test-publishable-key',
  authOptions: const AuthClientOptions(autoRefreshToken: false),
);

/// Login without a server: records the numbers OTPs were "sent" to.
class FakeAuthenticationRepository extends AuthenticationRepository {
  FakeAuthenticationRepository() : super(testSupabaseClient());

  final sentTo = <String>[];

  @override
  Future<void> sendOtp(String mobile) async => sentTo.add(mobile);
}

/// Overrides every app needs in tests: device storage and Supabase.
Future<List<Override>> baseOverrides({AuthenticationRepository? auth}) async {
  SharedPreferences.setMockInitialValues({});
  final localStorage = await SharedPreferences.getInstance();
  return [
    localStorageProvider.overrideWithValue(localStorage),
    supabaseClientProvider.overrideWithValue(testSupabaseClient()),
    authenticationRepositoryProvider.overrideWithValue(auth ?? FakeAuthenticationRepository()),
  ];
}

/// Pumps a single screen inside a MaterialApp with the given overrides.
Future<void> pumpScreen(WidgetTester tester, Widget screen, List<Override> overrides) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(home: screen),
    ),
  );
  await tester.pumpAndSettle();
}
