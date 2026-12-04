import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/authentication/authentication_repository.dart';
import '../../../utils/popups/loaders.dart';
import '../../app_control/controllers/app_config_controller.dart';
import '../../app_control/models/app_config.dart';
import '../../dashboard/controllers/push_controller.dart';
import '../../library/controllers/library_controller.dart';
import '../../subscription/controllers/subscription_controller.dart';
import 'auth_controller.dart';

/// -- Device limit: when one more device signs in, the database removes the oldest session (all apps and roles
/// together; the number is set by Administration). This guard notices it (on resume and every few minutes) and signs
/// this device out. On resume it also reloads Administration settings (maintenance, minimum version, payment mode)
/// and the subscription (for example after paying on the website).
class XSessionGuard extends ConsumerStatefulWidget {
  const XSessionGuard({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<XSessionGuard> createState() => _XSessionGuardState();
}

class _XSessionGuardState extends ConsumerState<XSessionGuard> {
  static const _interval = Duration(minutes: 5);

  /// Staff reload their permissions this often, so the owner's changes (or removal) reach them without a re-login.
  static const staffRefresh = Duration(minutes: 1);

  Timer? _timer;
  Timer? _staffTimer;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    // Sessions from before this version get their platform label too.
    WidgetsBinding.instance.addPostFrameCallback((_) => _register());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _staffTimer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (ref.read(currentUserIdProvider) == null) return;
    try {
      await ref.read(authenticationRepositoryProvider).registerSession(XPlatform.current);
    } catch (_) {
      // Only a label in the session list.
    }
  }

  void _onResume() {
    ref.invalidate(appConfigProvider);
    // Notifications may have been turned on in the phone's settings meanwhile.
    ref.invalidate(notificationStatusProvider);
    ref.read(pushControllerProvider).startIfAllowed();
    if (ref.read(currentUserIdProvider) != null) ref.invalidate(myRolesProvider);
    if (ref.read(currentLibraryIdProvider) != null) {
      ref.invalidate(myLibrariesProvider);
      ref.invalidate(currentSubscriptionProvider);
      ref.invalidate(scheduledChangeProvider);
    }
    _check();
  }

  Future<void> _check() async {
    if (ref.read(currentUserIdProvider) == null) return;
    try {
      final active = await ref.read(authenticationRepositoryProvider).sessionIsActive();
      if (!active) {
        final limit = ref.read(appConfigProvider).value?.deviceLimit ?? 3;
        await ref.read(authControllerProvider).logout();
        XLoaders.warningSnackBar(
          title: 'You were logged out',
          message:
              'Your account signed in on another device. Only $limit device${limit == 1 ? '' : 's'} can be '
              'logged in at once.',
        );
      }
    } catch (_) {
      // Offline: check again later.
    }
  }

  @override
  Widget build(BuildContext context) {
    // Check periodically only while signed in.
    ref.listen(currentUserIdProvider, (_, userId) {
      _timer?.cancel();
      _timer = userId == null ? null : Timer.periodic(_interval, (_) => _check());
    });
    // Staff: reload roles and permissions every minute while a staff library is open.
    ref.listen(resolvedRoleProvider.select((r) => r != null && !r.isAdministration && !r.isOwner), (_, staff) {
      _staffTimer?.cancel();
      _staffTimer = staff
          ? Timer.periodic(staffRefresh, (_) {
              ref.invalidate(myLibrariesProvider);
              ref.invalidate(myRolesProvider);
            })
          : null;
    });
    return widget.child;
  }
}
