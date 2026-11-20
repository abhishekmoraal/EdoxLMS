import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../library/controllers/library_controller.dart';
import '../../controllers/dashboard_controller.dart';
import '../../models/dashboard_models.dart';
import 'widgets/home_activity.dart';
import 'widgets/home_expired_prompt.dart';
import 'widgets/home_header.dart';
import 'widgets/home_quick_actions.dart';
import 'widgets/home_revenue_chart.dart';
import 'widgets/home_stats.dart';
import 'widgets/home_trial_banner.dart';

/// -- Library dashboard: greeting, numbers, revenue chart, quick actions, expired members, recent activity.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(dashboardProvider);
    final library = ref.watch(currentLibraryProvider);

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () {
            ref.invalidate(myLibrariesProvider);
            ref.invalidate(notificationsProvider);
            return ref.refresh(dashboardProvider.future);
          },
          child: ListView(
            padding: const EdgeInsets.all(XSizes.defaultSpace),
            children: [
              /// Header
              const XHomeHeader(),
              const SizedBox(height: XSizes.spaceBtwItems),

              /// Trial / expiry note
              if (library != null) XHomeTrialBanner(library: library),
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
                        XHomeExpiredPrompt(members: summary.expiredWithSeat),
                        const SizedBox(height: XSizes.spaceBtwItems),
                      ],

                      /// Numbers
                      XHomeStats(summary: summary),
                      const SizedBox(height: XSizes.spaceBtwSections),

                      /// Revenue overview
                      if (summary.canSeeMoney && summary.revenueByMonth.isNotEmpty) ...[
                        const XSectionHeading(title: 'Revenue overview', showActionButton: false),
                        const SizedBox(height: XSizes.spaceBtwItems),
                        XHomeRevenueChart(months: summary.revenueByMonth),
                        const SizedBox(height: XSizes.spaceBtwSections),
                      ],

                      /// Quick Actions
                      const XSectionHeading(title: 'Quick actions', showActionButton: false),
                      const SizedBox(height: XSizes.spaceBtwItems),
                      const XHomeQuickActions(),
                      const SizedBox(height: XSizes.spaceBtwSections),

                      /// Recent activities
                      const XSectionHeading(title: 'Recent activity', showActionButton: false),
                      const SizedBox(height: XSizes.sm),
                      XHomeActivity(events: summary.recentActivities),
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
