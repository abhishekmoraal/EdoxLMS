import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../common/widgets/appbar/appbar.dart';
import '../../../common/widgets/buttons/async_button.dart';
import '../../../common/widgets/charts/bar_chart.dart';
import '../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../common/widgets/loaders/async_view.dart';
import '../../../common/widgets/texts/section_heading.dart';
import '../../../utils/constants/colors.dart';
import '../../../utils/constants/enums.dart';
import '../../../utils/constants/sizes.dart';
import '../../../utils/helpers/helper_function.dart';
import '../../library/controllers/library_controller.dart';
import '../../personalization/screens/settings/widgets/export_data.dart';
import '../controllers/insights_controller.dart';
import '../models/insights_summary.dart';

/// -- Members joined, fees collected, renewals and expiries on any date, plus monthly income vs expenses.
class InsightsScreen extends ConsumerStatefulWidget {
  const InsightsScreen({super.key});

  @override
  ConsumerState<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends ConsumerState<InsightsScreen> {
  DateTime _day = XHelperFunctions.todayInIndia();

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2024),
      lastDate: XHelperFunctions.todayInIndia().add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _day = picked);
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(currentLibraryProvider)!;
    final textTheme = Theme.of(context).textTheme;
    if (!library.can(StaffPermission.viewInsights) && !library.isReadOnly) {
      return const Scaffold(
        appBar: XAppBar(title: Text('Insights')),
        body: XEmptyState(
          icon: Iconsax.lock,
          title: 'Insights are for the owner',
          subTitle: 'Ask the owner for access.',
        ),
      );
    }
    final insights = ref.watch(insightsProvider(_day));

    return Scaffold(
      appBar: const XAppBar(title: Text('Insights')),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(insightsProvider(_day).future),
        child: ListView(
          padding: const EdgeInsets.all(XSizes.defaultSpace),
          children: [
            /// Date
            Row(
              children: [
                IconButton(
                  onPressed: () => setState(() => _day = _day.subtract(const Duration(days: 1))),
                  icon: const Icon(Iconsax.arrow_left_2),
                ),
                Expanded(
                  child: InkWell(
                    onTap: _pickDay,
                    child: Column(
                      children: [
                        Text(XHelperFunctions.getFormattedDate(_day, format: 'EEEE'), style: textTheme.labelMedium),
                        Text(XHelperFunctions.getFormattedDate(_day), style: textTheme.headlineSmall),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() => _day = _day.add(const Duration(days: 1))),
                  icon: const Icon(Iconsax.arrow_right_3),
                ),
              ],
            ),
            const SizedBox(height: XSizes.spaceBtwItems),
            XAsyncView<InsightsSummary?>(
              value: insights,
              onRetry: () => ref.invalidate(insightsProvider(_day)),
              builder: (data) {
                if (data == null) return const SizedBox.shrink();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    /// Day numbers
                    Row(
                      children: [
                        _DayStat(
                          icon: Iconsax.user_add,
                          label: 'Joined',
                          value: '${data.membersJoined}',
                          color: XColors.members,
                        ),
                        _DayStat(
                          icon: Iconsax.money_recive,
                          label: 'Fees collected',
                          value: XHelperFunctions.formatRupees(data.feesCollected),
                          color: XColors.revenue,
                        ),
                      ],
                    ),
                    const SizedBox(height: XSizes.sm),
                    Row(
                      children: [
                        _DayStat(
                          icon: Iconsax.refresh_2,
                          label: 'Renewals',
                          value: '${data.renewals}',
                          color: XColors.primary,
                        ),
                        _DayStat(
                          icon: Iconsax.ticket_expired,
                          label: 'Expiries',
                          value: '${data.expiries}',
                          color: XColors.expired,
                        ),
                      ],
                    ),
                    if (data.expiringMembers.isNotEmpty) ...[
                      const SizedBox(height: XSizes.sm),
                      Text('Plans ending: ${data.expiringMembers.join(', ')}', style: textTheme.labelMedium),
                    ],
                    const SizedBox(height: XSizes.spaceBtwSections),

                    /// Income vs expenses
                    const XSectionHeading(title: 'Monthly income vs expenses', showActionButton: false),
                    const SizedBox(height: XSizes.spaceBtwItems),
                    XRoundedContainer(
                      child: XBarChart(
                        legend: ('Income', 'Expenses'),
                        groups: [
                          for (final m in data.incomeVsExpenses)
                            XBarGroup(label: m.shortLabel, value: m.amount, secondValue: m.secondAmount),
                        ],
                      ),
                    ),
                    const SizedBox(height: XSizes.sm),
                    if (data.incomeVsExpenses.isNotEmpty)
                      Text(
                        'This month: profit ${XHelperFunctions.formatRupees(data.incomeVsExpenses.last.amount - data.incomeVsExpenses.last.secondAmount)}',
                        style: textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: XSizes.spaceBtwSections),

            /// Monthly export
            if (library.isOwner)
              XAsyncButton(
                label: 'Download this month (CSV / Excel)',
                icon: Iconsax.document_download,
                outlined: true,
                errorTitle: 'Could not export',
                onPressed: () => XExportData.exportLibrary(ref, library, monthOnly: true),
              ),
          ],
        ),
      ),
    );
  }
}

class _DayStat extends StatelessWidget {
  const _DayStat({required this.icon, required this.label, required this.value, required this.color});

  final IconData icon;
  final String label, value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: XRoundedContainer(
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.18),
                child: Icon(icon, color: color, size: 20),
              ),
              const SizedBox(width: XSizes.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(child: Text(value, style: Theme.of(context).textTheme.headlineSmall)),
                    Text(
                      label,
                      style: Theme.of(context).textTheme.labelMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
