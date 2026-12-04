import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../common/widgets/appbar/appbar.dart';
import '../../../common/widgets/buttons/async_button.dart';
import '../../../common/widgets/charts/bar_chart.dart';
import '../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../common/widgets/loaders/async_view.dart';
import '../../../common/widgets/texts/section_heading.dart';
import '../../../routes/routes.dart';
import '../../../utils/constants/colors.dart';
import '../../../utils/constants/enums.dart';
import '../../../utils/constants/sizes.dart';
import '../../../utils/helpers/helper_function.dart';
import '../../library/controllers/library_controller.dart';
import '../../reports/screens/widgets/report_sheet.dart';
import '../controllers/insights_controller.dart';
import '../models/insights_report.dart';
import 'widgets/insights_widgets.dart';

/// -- Insights for a day, week, month or custom range, each number compared with the period before it:
/// money (income, expenses, salaries, profit, by method / new vs renewal / shift), seat occupancy today, members
/// (active, expiring, expired, renewal rate) and 6-month trends. Every number, bar and row opens what is behind it.
class InsightsScreen extends ConsumerStatefulWidget {
  const InsightsScreen({super.key, this.month, this.period});

  /// "2026-10": open that month (from a Home chart bar).
  final String? month;

  /// "day": open today (from Today's revenue on Home).
  final String? period;

  /// The period asked for by [month] / [period], or null for the default (this month).
  InsightsPeriod? requested(DateTime today) {
    if (period == 'day') return InsightsPeriod.day(today);
    final parts = (month ?? '').split('-');
    if (parts.length == 2) {
      final y = int.tryParse(parts[0]), m = int.tryParse(parts[1]);
      if (y != null && m != null && m >= 1 && m <= 12) return InsightsPeriod.month(DateTime(y, m));
    }
    return null;
  }

  @override
  ConsumerState<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends ConsumerState<InsightsScreen> {
  final _today = XHelperFunctions.todayInIndia();
  late InsightsPeriod _period = widget.requested(_today) ?? InsightsPeriod.month(_today);

  @override
  void didUpdateWidget(InsightsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The tab stays alive: a new link from Home (another month, or today) moves to that period.
    if (oldWidget.month != widget.month || oldWidget.period != widget.period) {
      final requested = widget.requested(_today);
      if (requested != null) _period = requested;
    }
  }

  Future<void> _pick() async {
    if (_period.type == InsightsPeriodType.custom) {
      final range = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2024),
        lastDate: _today.add(const Duration(days: 365)),
        initialDateRange: DateTimeRange(start: _period.from, end: _period.to),
      );
      if (range != null) setState(() => _period = InsightsPeriod.custom(range.start, range.end));
      return;
    }
    final picked = await showDatePicker(
      context: context,
      initialDate: _period.from,
      firstDate: DateTime(2024),
      lastDate: _today.add(const Duration(days: 365)),
      helpText: switch (_period.type) {
        InsightsPeriodType.week => 'Pick any day of the week',
        InsightsPeriodType.month => 'Pick any day of the month',
        _ => 'Pick a day',
      },
    );
    if (picked != null) setState(() => _period = InsightsPeriod.of(_period.type, picked));
  }

  void _setType(InsightsPeriodType type) {
    setState(() {
      _period = type == InsightsPeriodType.custom
          ? InsightsPeriod.custom(_today.subtract(const Duration(days: 29)), _today)
          : InsightsPeriod.of(type, _today);
    });
    if (type == InsightsPeriodType.custom) _pick();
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
    final report = ref.watch(insightsProvider(_period));

    return Scaffold(
      appBar: const XAppBar(title: Text('Insights')),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(insightsProvider(_period).future),
        child: ListView(
          padding: const EdgeInsets.all(XSizes.defaultSpace),
          children: [
            /// Period
            SegmentedButton<InsightsPeriodType>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: InsightsPeriodType.day, label: Text('Day')),
                ButtonSegment(value: InsightsPeriodType.week, label: Text('Week')),
                ButtonSegment(value: InsightsPeriodType.month, label: Text('Month')),
                ButtonSegment(value: InsightsPeriodType.custom, label: Text('Custom')),
              ],
              selected: {_period.type},
              onSelectionChanged: (selection) => _setType(selection.first),
            ),
            const SizedBox(height: XSizes.sm),
            Row(
              children: [
                IconButton(
                  tooltip: 'Previous',
                  onPressed: () => setState(() => _period = _period.shift(-1)),
                  icon: const Icon(Iconsax.arrow_left_2),
                ),
                Expanded(
                  child: InkWell(
                    key: const ValueKey('insights_period'),
                    onTap: _pick,
                    borderRadius: BorderRadius.circular(XSizes.sm),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: XSizes.xs),
                      child: Column(
                        children: [
                          Text(
                            _period.label(_today),
                            style: textTheme.headlineSmall,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text('Tap to choose · ${_period.comparedTo}', style: textTheme.labelMedium),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Next',
                  onPressed: _period.shift(1).from.isAfter(_today)
                      ? null
                      : () => setState(() => _period = _period.shift(1)),
                  icon: const Icon(Iconsax.arrow_right_3),
                ),
              ],
            ),
            const SizedBox(height: XSizes.spaceBtwItems),

            XAsyncView<InsightsReport?>(
              value: report,
              onRetry: () => ref.invalidate(insightsProvider(_period)),
              builder: (data) => data == null
                  ? const SizedBox.shrink()
                  : XInsightsBody(
                      report: data,
                      period: _period,
                      onPickMonth: (month) => setState(() => _period = InsightsPeriod.month(month)),
                    ),
            ),
            const SizedBox(height: XSizes.spaceBtwSections),

            /// Report download
            if (library.isOwner)
              XAsyncButton(
                label: 'Download Report',
                icon: Iconsax.document_download,
                outlined: true,
                errorTitle: 'Could not download the report',
                onPressed: () => XReportSheet.show(context, libraryId: library.id),
              ),
          ],
        ),
      ),
    );
  }
}

/// -- The numbers, breakdowns and charts of one period. Every tile, bar row and chart month can be tapped.
class XInsightsBody extends StatelessWidget {
  const XInsightsBody({super.key, required this.report, required this.period, required this.onPickMonth});

  final InsightsReport report;
  final InsightsPeriod period;
  final ValueChanged<DateTime> onPickMonth;

  static String money(num value) => XHelperFunctions.formatRupees(value);

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final cur = report.current;
    final prev = report.previous;
    final payments = report.payments;
    final expenses = report.expenses.where((e) => !e.isSalary).toList();
    final salaries = report.expenses.where((e) => e.isSalary).toList();
    final periodLabel = period.label(XHelperFunctions.todayInIndia());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        /// Money and members of the period
        XInsightGrid(
          children: [
            XInsightTile(
              icon: Iconsax.money_recive,
              label: 'Income',
              value: money(cur.income),
              color: XColors.revenue,
              change: insightsChange(cur.income, prev.income),
              onTap: () => XInsightSheets.payments(context, title: 'Income · $periodLabel', payments: payments),
            ),
            XInsightTile(
              icon: Iconsax.trend_up,
              label: 'Profit',
              value: money(cur.profit),
              color: cur.profit < 0 ? XColors.error : XColors.success,
              change: insightsChange(cur.profit, prev.profit),
              onTap: () => XInsightSheets.payments(
                context,
                title: 'Profit · $periodLabel',
                payments: payments,
                note:
                    'Income ${money(cur.income)} − expenses ${money(cur.expenses)} − staff salaries '
                    '${money(cur.salaries)} = ${money(cur.profit)}. Open Expenses or Staff salaries to see those.',
              ),
            ),
            XInsightTile(
              icon: Iconsax.wallet_minus,
              label: 'Expenses',
              value: money(cur.expenses),
              color: XColors.expired,
              change: insightsChange(cur.expenses, prev.expenses),
              higherIsBetter: false,
              onTap: () => XInsightSheets.expenses(context, title: 'Expenses · $periodLabel', items: expenses),
            ),
            XInsightTile(
              icon: Iconsax.user_tag,
              label: 'Staff salaries',
              value: money(cur.salaries),
              color: XColors.pending,
              change: insightsChange(cur.salaries, prev.salaries),
              higherIsBetter: false,
              onTap: () => XInsightSheets.expenses(context, title: 'Staff salaries · $periodLabel', items: salaries),
            ),
            XInsightTile(
              icon: Iconsax.user_add,
              label: 'New members',
              value: '${cur.newMembers}',
              color: XColors.members,
              change: insightsChange(cur.newMembers, prev.newMembers),
              onTap: () => XInsightSheets.payments(
                context,
                title: 'New members · $periodLabel',
                payments: payments.where((p) => p.isNew).toList(),
              ),
            ),
            XInsightTile(
              icon: Iconsax.repeat,
              label: 'Renewals',
              value: '${cur.renewals}',
              color: XColors.primary,
              change: insightsChange(cur.renewals, prev.renewals),
              onTap: () => XInsightSheets.payments(
                context,
                title: 'Renewals · $periodLabel',
                payments: payments.where((p) => !p.isNew).toList(),
              ),
            ),
            XInsightTile(
              icon: Iconsax.receipt_2,
              label: 'Payments',
              value: '${cur.payments}',
              color: XColors.info,
              change: insightsChange(cur.payments, prev.payments),
              onTap: () => XInsightSheets.payments(context, title: 'Payments · $periodLabel', payments: payments),
            ),
            XInsightTile(
              icon: Iconsax.user_tick,
              label: 'Avg. per member',
              value: money(cur.averageFee.round()),
              color: XColors.secondary,
              change: insightsChange(cur.averageFee, prev.averageFee),
              onTap: () => XInsightSheets.payments(
                context,
                title: 'Average per member · $periodLabel',
                payments: payments,
                note: '${money(cur.income)} paid by ${cur.payingMembers} member${cur.payingMembers == 1 ? '' : 's'}',
              ),
            ),
          ],
        ),
        const SizedBox(height: XSizes.spaceBtwSections),

        /// Members
        const XSectionHeading(title: 'Members', showActionButton: false),
        const SizedBox(height: XSizes.sm),
        XInsightGrid(
          children: [
            XInsightTile(
              icon: Iconsax.people,
              label: 'Active today',
              value: '${report.activeMembers}',
              color: XColors.members,
              onTap: () => context.push(XRoutes.members),
            ),
            XInsightTile(
              icon: Iconsax.timer_1,
              label: 'Expiring in 7 days',
              value: '${report.expiringSoon.length}',
              color: XColors.warning,
              onTap: () => XInsightSheets.members(
                context,
                title: 'Expiring in 7 days',
                members: report.expiringSoon,
                subtitle: (m) => '${m.shiftName} · ends ${XHelperFunctions.getFormattedDate(m.endDate!)}',
              ),
            ),
            XInsightTile(
              icon: Iconsax.ticket_expired,
              label: 'Expired',
              value: '${report.expired.length}',
              color: XColors.expired,
              onTap: () => XInsightSheets.members(
                context,
                title: 'Expired members',
                members: report.expired,
                subtitle: (m) =>
                    m.endDate == null ? 'No plan' : 'Ended ${XHelperFunctions.getFormattedDate(m.endDate!)}',
              ),
            ),
            XInsightTile(
              icon: Iconsax.chart_2,
              label: report.dueCount == 0 ? 'Renewal rate' : 'Renewed ${cur.renewals} of ${report.dueCount}',
              value: report.renewalRate == null ? '—' : '${(report.renewalRate! * 100).round()}%',
              color: XColors.primary,
              onTap: () => XInsightSheets.members(
                context,
                title: 'Plans due · $periodLabel',
                note: 'renewed ${cur.renewals}, not renewed ${report.lapsed.length}',
                members: [
                  for (final p in payments.where((p) => !p.isNew && p.memberId != null))
                    InsightsMember(memberId: p.memberId!, memberName: p.memberName),
                  ...report.lapsed,
                ],
                subtitle: (m) => m.endDate == null
                    ? 'Renewed'
                    : 'Not renewed · ${m.shiftName} ended ${XHelperFunctions.getFormattedDate(m.endDate!)}',
              ),
            ),
          ],
        ),
        const SizedBox(height: XSizes.spaceBtwSections),

        /// Trends
        const XSectionHeading(title: 'Income vs expenses · 6 months', showActionButton: false),
        const SizedBox(height: XSizes.sm),
        XRoundedContainer(
          child: Column(
            children: [
              XBarChart(
                legend: ('Income', 'Expenses'),
                highlight: _monthIndex(),
                onTap: (i) => onPickMonth(report.months[i].month),
                groups: [
                  for (final m in report.months)
                    XBarGroup(label: m.shortLabel, value: m.income, secondValue: m.expenses),
                ],
              ),
              const SizedBox(height: XSizes.xs),
              Text('Tap a month to see it', style: textTheme.labelSmall),
            ],
          ),
        ),
        const SizedBox(height: XSizes.spaceBtwItems),
        const XSectionHeading(title: 'New members · 6 months', showActionButton: false),
        const SizedBox(height: XSizes.sm),
        XRoundedContainer(
          child: XBarChart(
            color: XColors.members,
            height: 150,
            highlight: _monthIndex(),
            valueLabel: (v) => '${v.round()}',
            onTap: (i) => onPickMonth(report.months[i].month),
            groups: [for (final m in report.months) XBarGroup(label: m.shortLabel, value: m.newMembers.toDouble())],
          ),
        ),
      ],
    );
  }

  /// The month of the chosen period in the 6-month charts (null when it is not one of them).
  int? _monthIndex() {
    final i = report.months.indexWhere((m) => m.month.year == period.to.year && m.month.month == period.to.month);
    return i < 0 ? null : i;
  }
}
