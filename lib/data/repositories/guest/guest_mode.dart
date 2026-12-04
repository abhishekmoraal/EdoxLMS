import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/authentication/controllers/auth_controller.dart';
import '../../../utils/constants/api_constants.dart';
import '../supabase_client.dart';
import 'demo_data.dart';
import 'guest_backend.dart';

/// -- Guest mode: nobody is signed in. The app shows the demo library instead of a login wall.
final guestModeProvider = Provider<bool>((ref) => ref.watch(currentUserIdProvider) == null);

/// -- The guest's Supabase client: no session, and its HTTP layer is [XGuestBackend], so no request ever leaves the
/// device (reads come from the demo data, writes are refused).
final guestClientProvider = Provider<SupabaseClient>((ref) {
  final client = SupabaseClient(
    XApiConstants.supabaseUrl,
    XApiConstants.supabasePublishableKey,
    httpClient: XGuestBackend(XDemoData.build()),
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
  ref.onDispose(client.dispose);
  return client;
});

/// -- The client every data repository uses: the demo backend for guests, Supabase once signed in. (Sign-in and the
/// Administration settings read before sign-in keep using [supabaseClientProvider].)
final dataClientProvider = Provider<SupabaseClient>(
  (ref) => ref.watch(guestModeProvider) ? ref.watch(guestClientProvider) : ref.watch(supabaseClientProvider),
);

/// -- Where the guest was when asked to create an account: the app goes back there after sign in (when it exists in
/// the real library too).
final guestReturnProvider = NotifierProvider<GuestReturnController, String?>(GuestReturnController.new);

class GuestReturnController extends Notifier<String?> {
  @override
  String? build() => null;

  /// Remembers [location] without demo ids (a demo member's page becomes the member list).
  void remember(String location) {
    final parts = Uri.parse(location).path.split('/');
    final cut = parts.indexWhere(XDemoData.isDemoId);
    final path = cut < 0 ? parts.join('/') : parts.take(cut).join('/');
    state = path.isEmpty ? null : path;
  }

  void clear() => state = null;
}
