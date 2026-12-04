import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../common/widgets/animations/animations.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../library/controllers/library_controller.dart';
import '../../../members/controllers/member_controller.dart';
import '../../../seats/controllers/seat_controller.dart';
import '../../controllers/dashboard_controller.dart';
import '../../models/dashboard_models.dart';
import '../../models/home_today.dart';
import 'widgets/home_activity.dart';
import 'widgets/home_expired_prompt.dart';
import 'widgets/home_header.dart';
import 'widgets/home_quick_actions.dart';
import 'widgets/home_search.dart';
import 'widgets/home_stats.dart';
import 'widgets/home_today.dart';
import 'widgets/home_trial_banner.dart';

/// -- Library dashboard: greeting, member search, today's to-do list, numbers (all tappable), seats right now,
/// revenue chart, quick actions and recent activity. Sections slide in one after another.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  /// Plans that ended and were not renewed, with Renew / Remind (from Pending fees and Expired plans).
  static void showFeesDue(BuildContext context, WidgetRef ref) {
    final library = ref.read(currentLibraryProvider);
    final members = ref.read(membersProvider).value ?? const [];
    if (library == null) return;
    final todo = HomeTodo.from(members);
    XDialogs.sheet(
      context,
      title: 'Fees due · ${todo.feesDue.length}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Plans that ended and were not renewed · about ${XHelperFunctions.formatRupees(todo.feesDueAmount)} '
            'a month',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          if (todo.feesDue.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: XSizes.md),
              child: Text('No fees due.'),
            ),
          for (final item in todo.feesDue)
            XHomeTodoRow(item: item, library: library, renew: true, remind: true, inSheet: true),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(dashboardProvider);
    final library = ref.watch(currentLibraryProvider);

    /// Staggered entrance: each section starts a little after the one above.
    Widget appear(int order, Widget child) => XFadeSlideIn(
      delay: Duration(milliseconds: 70 * order),
      child: child,
    );

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () {
            ref.invalidate(myLibrariesProvider);
            ref.invalidate(notificationsProvider);
            ref.invalidate(membersProvider);
            ref.invalidate(assignmentsProvider);
            ref.invalidate(seatsProvider);
            return ref.refresh(dashboardProvider.future);
          },
          child: ListView(
            padding: const EdgeInsets.all(XSizes.defaultSpace),
            children: [
              /// Header
              appear(0, const XHomeHeader()),
              const SizedBox(height: XSizes.spaceBtwItems),

              /// Member search
              appear(1, const XHomeSearch()),
              const SizedBox(height: XSizes.spaceBtwItems),

              /// Trial / expiry note
              if (library != null) appear(2, XHomeTrialBanner(library: library)),
              const SizedBox(height: XSizes.spaceBtwItems),

              XAsyncView<DashboardSummary?>(
                value: dashboard,
                onRetry: () => ref.invalidate(dashboardProvider),
                builder: (summary) {
                  if (summary == null) return const SizedBox.shrink();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      /// Expired members still on seats
                      if (summary.expiredWithSeat.isNotEmpty) ...[
                        appear(3, XHomeExpiredPrompt(members: summary.expiredWithSeat)),
                        const SizedBox(height: XSizes.spaceBtwItems),
                      ],

                      /// Today's to-do list
                      appear(4, const XHomeToday()),
                      const SizedBox(height: XSizes.spaceBtwSections),

                      /// Numbers
                      appear(5, XHomeStats(summary: summary, onFeesDue: () => showFeesDue(context, ref))),
                      const SizedBox(height: XSizes.spaceBtwSections),

                      /// Quick Actions
                      appear(
                        8,
                        const Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            XSectionHeading(title: 'Quick actions', showActionButton: false),
                            SizedBox(height: XSizes.spaceBtwItems),
                            XHomeQuickActions(),
                          ],
                        ),
                      ),
                      const SizedBox(height: XSizes.spaceBtwSections),

                      /// Recent activities
                      appear(
                        9,
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const XSectionHeading(title: 'Recent activity', showActionButton: false),
                            const SizedBox(height: XSizes.sm),
                            XHomeActivity(events: summary.recentActivities),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
