import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../data/repositories/guest/guest_mode.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/device/notification_permission.dart';
import '../../../../../utils/popups/loaders.dart';
import '../../../../library/controllers/library_controller.dart';
import '../../../controllers/push_controller.dart';

/// -- Put around the first screen after sign in (Home, the role picker, Administration). Once per app run it starts
/// push when allowed, and shows "Allow notifications?" when the rules say so (not allowed yet, not blocked, at most
/// 3 times, 3 days apart).
class XNotificationGate extends ConsumerStatefulWidget {
  const XNotificationGate({super.key, required this.child, this.trackLibrary = false});

  final Widget child;

  /// Inside a library (Home): when another library is opened, the device token moves to it.
  final bool trackLibrary;

  @override
  ConsumerState<XNotificationGate> createState() => _XNotificationGateState();
}

class _XNotificationGateState extends ConsumerState<XNotificationGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    // Guest mode: no prompt until the guest has an account (then it runs right after sign in / sign up).
    if (ref.read(guestModeProvider)) return;
    final push = ref.read(pushControllerProvider);
    unawaited(push.startIfAllowed());
    if (push.promptCheckedThisRun) return;
    push.promptCheckedThisRun = true;
    try {
      if (!await ref.read(notificationPromptProvider.notifier).shouldAsk()) return;
    } catch (_) {
      return; // no permission plugin on this platform
    }
    if (mounted) await XNotificationPrompt.show(context, ref);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(guestModeProvider, (wasGuest, guest) {
      if (wasGuest == true && !guest) WidgetsBinding.instance.addPostFrameCallback((_) => _run());
    });
    if (widget.trackLibrary) {
      ref.listen(currentLibraryIdProvider, (previous, next) {
        if (previous != next && next != null) ref.read(pushControllerProvider).libraryChanged();
      });
    }
    return widget.child;
  }
}

/// -- "Allow notifications?" with Allow (shows the system popup) and Not now (no popup; asked again in a few days).
class XNotificationPrompt {
  XNotificationPrompt._();

  static Future<void> show(BuildContext context, WidgetRef ref) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        key: const ValueKey('notification_prompt'),
        icon: Container(
          padding: const EdgeInsets.all(XSizes.md),
          decoration: BoxDecoration(color: XColors.primary.withValues(alpha: 0.12), shape: BoxShape.circle),
          child: const Icon(Iconsax.notification_bing, color: XColors.primary, size: 32),
        ),
        title: const Text('Allow notifications?'),
        content: const Text(
          'Get alerts for fee payments, expiring plans, daily summary and announcements.',
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(
            key: const ValueKey('notification_not_now'),
            onPressed: () {
              ref.read(notificationPromptProvider.notifier).record(allowed: false);
              Navigator.of(dialogContext).pop();
            },
            child: const Text('Not now'),
          ),
          ElevatedButton(
            key: const ValueKey('notification_allow'),
            onPressed: () => allow(dialogContext, ref),
            child: const Text('Allow'),
          ),
        ],
      ),
    );
  }

  /// Shows the system popup (started straight from the tap, so browsers allow it), then starts push if granted.
  static Future<void> allow(BuildContext dialogContext, WidgetRef ref) async {
    final request = ref.read(notificationPermissionProvider).request();
    final navigator = Navigator.of(dialogContext);
    await ref.read(notificationPromptProvider.notifier).record(allowed: true);
    if (navigator.mounted) navigator.pop();
    XNotificationStatus status;
    try {
      status = await request;
    } catch (_) {
      status = XNotificationStatus.unsupported;
    }
    ref.invalidate(notificationStatusProvider);
    if (status == XNotificationStatus.granted) {
      await ref.read(pushControllerProvider).startIfAllowed();
    } else if (status != XNotificationStatus.unsupported) {
      XLoaders.warningSnackBar(
        title: 'Notifications are off',
        message: 'You can turn them on any time in Settings > Notifications.',
      );
    }
  }
}
