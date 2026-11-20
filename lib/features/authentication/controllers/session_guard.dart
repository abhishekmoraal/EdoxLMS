import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/authentication/authentication_repository.dart';
import '../../../utils/popups/loaders.dart';
import 'auth_controller.dart';

/// -- Max 3 devices: when a 4th device signs in, the oldest session is removed on the server.
/// This guard notices it (on resume and every few minutes) and signs this device out.
class XSessionGuard extends ConsumerStatefulWidget {
  const XSessionGuard({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<XSessionGuard> createState() => _XSessionGuardState();
}

class _XSessionGuardState extends ConsumerState<XSessionGuard> {
  static const _interval = Duration(minutes: 5);

  Timer? _timer;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _check);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (ref.read(currentUserIdProvider) == null) return;
    try {
      final active = await ref.read(authenticationRepositoryProvider).sessionIsActive();
      if (!active) {
        await ref.read(authControllerProvider).logout();
        XLoaders.warningSnackBar(
          title: 'You were logged out',
          message: 'Your account signed in on another device. Only 3 devices can be logged in at once.',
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
    return widget.child;
  }
}
