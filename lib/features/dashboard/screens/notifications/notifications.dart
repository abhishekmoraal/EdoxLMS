import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../data/repositories/guest/guest_mode.dart';
import '../../../../data/repositories/notifications/notification_repository.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/logging/logger.dart';
import '../../controllers/dashboard_controller.dart';
import '../../models/dashboard_models.dart';

/// -- Daily summaries, messages from Administration and support replies. Opening marks them read.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    // Mark as read after a short look, so unread ones are still highlighted while opening.
    // Guest mode: the demo notifications stay as they are (nothing is saved).
    if (ref.read(guestModeProvider)) return;
    Future.delayed(const Duration(seconds: 2), () async {
      if (!mounted) return;
      try {
        await ref.read(notificationRepositoryProvider).markAllRead();
        if (mounted) ref.invalidate(notificationsProvider);
      } catch (e) {
        XLoggerHelper.warning('Could not mark notifications as read: $e'); // they stay unread; nothing else breaks
      }
    });
  }

  static IconData _icon(String kind) => switch (kind) {
    'daily_summary' => Iconsax.chart_2,
    'platform' => Iconsax.volume_high,
    _ => Iconsax.notification,
  };

  @override
  Widget build(BuildContext context) {
    final notifications = ref.watch(notificationsProvider);
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: const XAppBar(title: Text('Notifications'), showBackArrow: true),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(notificationsProvider.future),
        child: XAsyncView<List<NotificationModel>>(
          value: notifications,
          onRetry: () => ref.invalidate(notificationsProvider),
          builder: (list) {
            if (list.isEmpty) {
              return ListView(
                children: const [
                  XEmptyState(
                    icon: Iconsax.notification,
                    title: 'No notifications',
                    subTitle: 'Your daily summary arrives here every evening.',
                  ),
                ],
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.all(XSizes.defaultSpace),
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(height: XSizes.sm),
              itemBuilder: (context, index) {
                final n = list[index];
                return XRoundedContainer(
                  showBorder: !n.isRead,
                  borderColor: XColors.primary,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(_icon(n.kind), color: XColors.primary),
                      const SizedBox(width: XSizes.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(n.title, style: textTheme.titleLarge),
                            const SizedBox(height: XSizes.xs),
                            Text(n.body, style: textTheme.bodyMedium),
                            const SizedBox(height: XSizes.xs),
                            Text(XHelperFunctions.formatDateTime(n.createdAt), style: textTheme.labelMedium),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
