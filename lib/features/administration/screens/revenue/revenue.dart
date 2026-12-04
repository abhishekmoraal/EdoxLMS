import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/charts/bar_chart.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/helpers/launcher_helper.dart';
import '../../../insights/screens/widgets/insights_widgets.dart';
import '../../controllers/administration_controller.dart';
import '../../models/admin_control_models.dart';

/// -- Platform revenue (Razorpay payments) for 12 months, by plan, library counts, trial → paid conversion and
/// libraries ending in 7 days. Every number opens the libraries or payments behind it.
class AdminRevenueScreen extends ConsumerWidget {
  const AdminRevenueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = ref.watch(adminRevenueProvider);

    return Scaffold(
      appBar: const XAppBar(title: Text('Revenue analytics'), showBackArrow: true),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(adminRevenueProvider.future),
        child: XAsyncView<RevenueReport>(
          value: report,
          onRetry: () => ref.invalidate(adminRevenueProvider),
          builder: (r) => XRevenueView(report: r),
        ),
      ),
    );
  }
}

class XRevenueView extends StatelessWidget {
  const XRevenueView({super.key, required this.report});

  final RevenueReport report;

  void _libraries(BuildContext context, LibraryGroup group) => context.push(XRoutes.adminLibrariesIn(group.name));

  @override
  Widget build(BuildContext context) {
    final r = report;
    final textTheme = Theme.of(context).textTheme;
    final maxPlan = r.byPlan.fold<double>(0, (max, p) => p.amount > max ? p.amount : max);
    final thisMonth = r.months.isEmpty ? null : r.months.last;

    return ListView(
      padding: const EdgeInsets.all(XSizes.defaultSpace),
      children: [
        /// Total
        InkWell(
          onTap: () => XRevenueSheets.payments(context, title: 'Payments in the last 12 months', items: r.payments),
          borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
          child: XRoundedContainer(
            backgroundColor: XColors.primary,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Revenue, last 12 months', style: textTheme.labelMedium!.apply(color: Colors.white70)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    XHelperFunctions.formatRupees(r.total),
                    style: textTheme.headlineMedium!.apply(color: Colors.white),
                  ),
                ),
                Text(
                  '${r.paymentCount} payment${r.paymentCount == 1 ? '' : 's'} · tap to see them',
                  style: textTheme.labelMedium!.apply(color: Colors.white70),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: XSizes.spaceBtwItems),

        /// Numbers
        XInsightGrid(
          children: [
            XInsightTile(
              icon: Iconsax.wallet_money,
              label: 'This month',
              value: XHelperFunctions.formatRupees(r.thisMonth),
              color: XColors.revenue,
              change: r.monthChange,
              onTap: thisMonth == null
                  ? null
                  : () => XRevenueSheets.payments(
                      context,
                      title: 'Payments in ${thisMonth.label(withYear: true)}',
                      items: r.paymentsIn(thisMonth.month),
                    ),
            ),
            XInsightTile(
              icon: Iconsax.trend_up,
              label: 'Trial → paid',
              value: '${r.conversion.toStringAsFixed(r.conversion % 1 == 0 ? 0 : 1)}%',
              color: XColors.members,
              onTap: () => XRevenueSheets.conversion(context, r),
            ),
            XInsightTile(
              icon: Iconsax.crown_1,
              label: 'Paid libraries',
              value: '${r.paidActive}',
              color: XColors.success,
              onTap: () => _libraries(context, LibraryGroup.paid),
            ),
            XInsightTile(
              icon: Iconsax.timer_1,
              label: 'On trial',
              value: '${r.trialActive}',
              color: XColors.info,
              onTap: () => _libraries(context, LibraryGroup.trial),
            ),
            XInsightTile(
              icon: Iconsax.calendar_remove,
              label: 'Expired',
              value: '${r.expired}',
              color: XColors.error,
              onTap: () => _libraries(context, LibraryGroup.expired),
            ),
            XInsightTile(
              icon: Iconsax.lock,
              label: 'Suspended',
              value: '${r.suspended}',
              color: XColors.warning,
              onTap: () => _libraries(context, LibraryGroup.suspended),
            ),
            XInsightTile(
              icon: Iconsax.building_4,
              label: 'All libraries',
              value: '${r.libraries}',
              color: XColors.primary,
              onTap: () => _libraries(context, LibraryGroup.all),
            ),
            XInsightTile(
              icon: Iconsax.calendar_tick,
              label: 'Ending in 7 days',
              value: '${r.expiring.length}',
              color: XColors.pending,
              onTap: () => _libraries(context, LibraryGroup.endingSoon),
            ),
          ],
        ),
        const SizedBox(height: XSizes.spaceBtwSections),

        /// Month by month
        const XSectionHeading(title: 'Month by month', showActionButton: false),
        Text('Tap a month for its payments.', style: textTheme.labelMedium),
        const SizedBox(height: XSizes.sm),
        XRoundedContainer(
          child: XBarChart(
            groups: [for (final m in r.months) XBarGroup(label: m.label(), value: m.amount)],
            onTap: (i) => XRevenueSheets.payments(
              context,
              title: 'Payments in ${r.months[i].label(withYear: true)}',
              items: r.paymentsIn(r.months[i].month),
            ),
          ),
        ),
        const SizedBox(height: XSizes.spaceBtwSections),

        /// By plan
        const XSectionHeading(title: 'By plan', showActionButton: false),
        if (r.byPlan.isEmpty) Text('No payments in the last 12 months.', style: textTheme.labelMedium),
        for (final p in r.byPlan)
          XInsightBarRow(
            label: p.plan,
            value: XHelperFunctions.formatRupees(p.amount),
            detail: '${p.payments} paid',
            fraction: maxPlan == 0 ? 0 : p.amount / maxPlan,
            onTap: () => XRevenueSheets.payments(context, title: p.plan, items: r.paymentsOf(p.plan)),
          ),
        const SizedBox(height: XSizes.spaceBtwSections),

        /// Ending soon
        const XSectionHeading(title: 'Ending in 7 days', showActionButton: false),
        if (r.expiring.isEmpty) Text('No library ends in the next 7 days.', style: textTheme.labelMedium),
        for (final l in r.expiring)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Iconsax.timer_1, color: l.isTrial ? XColors.info : XColors.warning),
            title: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${l.isTrial ? 'Trial' : 'Plan'} ends ${XHelperFunctions.formatDateTime(l.accessUntil)}'),
            trailing: l.ownerPhone == null
                ? null
                : IconButton(
                    tooltip: 'Call owner',
                    onPressed: () => XLauncher.call(l.ownerPhone!),
                    icon: const Icon(Iconsax.call),
                  ),
            onTap: () => context.push(XRoutes.adminLibrary(l.id)),
          ),
      ],
    );
  }
}

/// -- Sheets behind the revenue numbers. A payment opens its library.
class XRevenueSheets {
  XRevenueSheets._();

  static Future<void> payments(BuildContext context, {required String title, required List<RevenuePayment> items}) {
    final router = GoRouter.of(context);
    final total = items.fold<double>(0, (sum, p) => sum + p.amount);
    return XDialogs.sheet(
      context,
      title: title,
      child: Builder(
        builder: (sheetContext) {
          final textTheme = Theme.of(sheetContext).textTheme;
          if (items.isEmpty) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: XSizes.spaceBtwSections),
              child: Text('No payments.', style: textTheme.labelMedium, textAlign: TextAlign.center),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${items.length} payment${items.length == 1 ? '' : 's'} · ${XHelperFunctions.formatRupees(total)}',
                style: textTheme.titleMedium,
              ),
              for (final p in items)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(child: Icon(Iconsax.receipt_2, size: 18)),
                  title: Text(p.libraryName, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    '${p.plan ?? 'Plan'}${p.months == null ? '' : ' · ${p.months} month${p.months == 1 ? '' : 's'}'}'
                    ' · ${XHelperFunctions.formatDateTime(p.paidAt)}',
                  ),
                  trailing: Text(XHelperFunctions.formatRupees(p.amount), style: textTheme.titleSmall),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    router.push(XRoutes.adminLibrary(p.libraryId));
                  },
                ),
            ],
          );
        },
      ),
    );
  }

  /// How the conversion is worked out, and the libraries that paid.
  static Future<void> conversion(BuildContext context, RevenueReport r) {
    final router = GoRouter.of(context);
    return XDialogs.sheet(
      context,
      title: 'Trial → paid',
      child: Builder(
        builder: (sheetContext) {
          final textTheme = Theme.of(sheetContext).textTheme;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${r.everPaid} of ${r.libraries} libraries have paid at least once '
                '(${r.conversion.toStringAsFixed(1)}%).',
                style: textTheme.titleMedium,
              ),
              const SizedBox(height: XSizes.spaceBtwItems),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  router.push(XRoutes.adminLibrariesIn(LibraryGroup.paid.name));
                },
                icon: const Icon(Iconsax.crown_1),
                label: const Text('Paid libraries'),
              ),
              const SizedBox(height: XSizes.sm),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  router.push(XRoutes.adminLibrariesIn(LibraryGroup.trial.name));
                },
                icon: const Icon(Iconsax.timer_1),
                label: const Text('Libraries on trial'),
              ),
            ],
          );
        },
      ),
    );
  }
}
