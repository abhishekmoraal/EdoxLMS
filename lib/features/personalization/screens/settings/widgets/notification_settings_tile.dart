import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/form/form_fields.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/device/notification_permission.dart';
import '../../../../dashboard/controllers/push_controller.dart';

/// -- Settings > Notifications: On / Off for this device. Off and still askable: "Turn on" (system popup). Blocked:
/// "Open settings" (the phone's app settings) or, in a browser, how to allow it from the address bar.
class XNotificationSettingsTile extends ConsumerWidget {
  const XNotificationSettingsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(notificationStatusProvider).value;
    final textTheme = Theme.of(context).textTheme;
    final on = status == XNotificationStatus.granted;

    final subTitle = switch (status) {
      XNotificationStatus.granted => 'Fee payments, expiring plans, daily summary and announcements',
      XNotificationStatus.blocked =>
        kIsWeb
            ? 'Blocked in this browser. Allow it from the lock icon next to the address.'
            : 'Turned off in your phone settings',
      XNotificationStatus.unsupported => 'Not available on this device',
      _ => 'Get alerts for fee payments, expiring plans and announcements',
    };

    Widget? action;
    if (status == XNotificationStatus.notAsked) {
      action = TextButton(
        key: const ValueKey('notifications_turn_on'),
        onPressed: () => _turnOn(ref),
        child: const Text('Turn on'),
      );
    } else if (status == XNotificationStatus.blocked && !kIsWeb) {
      action = TextButton(
        key: const ValueKey('notifications_open_settings'),
        onPressed: () => ref.read(notificationPermissionProvider).openSettings(),
        child: const Text('Open settings'),
      );
    }

    return ListTile(
      key: const ValueKey('notification_settings'),
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Iconsax.notification, size: 28, color: XColors.primary),
      title: Row(
        children: [
          Flexible(child: Text('Notifications', style: textTheme.titleMedium)),
          const SizedBox(width: 8),
          if (status != null && status != XNotificationStatus.unsupported)
            XStatusChip(label: on ? 'On' : 'Off', color: on ? XColors.success : XColors.darkGrey),
        ],
      ),
      subtitle: Text(subTitle, style: textTheme.labelMedium),
      trailing: action,
    );
  }

  /// The system popup straight from the tap (browsers need that), then push starts if allowed.
  Future<void> _turnOn(WidgetRef ref) async {
    final status = await ref.read(notificationPermissionProvider).request();
    await ref.read(notificationPromptProvider.notifier).record(allowed: true);
    ref.invalidate(notificationStatusProvider);
    if (status == XNotificationStatus.granted) await ref.read(pushControllerProvider).startIfAllowed();
  }
}
