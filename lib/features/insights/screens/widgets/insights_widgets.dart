import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../models/insights_report.dart';

/// -- A number on the Insights screen: icon, value, label, change against the previous period. Tap for details.
class XInsightTile extends StatelessWidget {
  const XInsightTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    this.change,
    this.higherIsBetter = true,
    this.onTap,
  });

  final IconData icon;
  final String label, value;
  final Color color;

  /// "+12%", "−5%", "New" or null.
  final String? change;

  /// Expenses: a rise is shown in red.
  final bool higherIsBetter;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final up = change != null && (change!.startsWith('+') || change == 'New');
    final down = change != null && change!.startsWith('−');
    final changeColor = !up && !down ? XColors.darkGrey : (up == higherIsBetter ? XColors.success : XColors.error);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
      child: XRoundedContainer(
        padding: const EdgeInsets.all(XSizes.sm + 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: color.withValues(alpha: 0.18),
                  child: Icon(icon, color: color, size: 18),
                ),
                const Spacer(),
                if (change != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: changeColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      change!,
                      style: TextStyle(color: changeColor, fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: XSizes.sm),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value, style: textTheme.headlineSmall),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(label, style: textTheme.labelMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                if (onTap != null) const Icon(Iconsax.arrow_right_3, size: 14, color: XColors.darkGrey),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// -- Tiles two per row (three on wide screens).
class XInsightGrid extends StatelessWidget {
  const XInsightGrid({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final perRow = constraints.maxWidth >= 720 ? 4 : (constraints.maxWidth >= 480 ? 3 : 2);
        final width = (constraints.maxWidth - XSizes.sm * (perRow - 1)) / perRow;
        return Wrap(
          spacing: XSizes.sm,
          runSpacing: XSizes.sm,
          children: [for (final child in children) SizedBox(width: width, child: child)],
        );
      },
    );
  }
}

/// -- A row with a bar: label, value, share of the whole. Tap for the records behind it.
class XInsightBarRow extends StatelessWidget {
  const XInsightBarRow({
    super.key,
    required this.label,
    required this.value,
    required this.fraction,
    this.detail,
    this.color = XColors.primary,
    this.onTap,
  });

  final String label, value;
  final String? detail;
  final double fraction;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(XSizes.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: XSizes.xs + 2, horizontal: XSizes.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(label, style: textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                if (detail != null) Text('$detail  ', style: textTheme.labelMedium),
                Text(value, style: textTheme.titleSmall),
                if (onTap != null) const Icon(Iconsax.arrow_right_3, size: 14, color: XColors.darkGrey),
              ],
            ),
            const SizedBox(height: XSizes.xs),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: fraction.isNaN ? 0 : fraction.clamp(0, 1),
                minHeight: 6,
                color: color,
                backgroundColor: color.withValues(alpha: 0.15),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// -- Detail sheets behind the numbers. Rows open the member or the seat.
class XInsightSheets {
  XInsightSheets._();

  static Widget _empty(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: XSizes.md),
    child: Text('Nothing in this period.', style: Theme.of(context).textTheme.labelMedium),
  );

  /// Closes the sheet, then opens [route].
  static void _open(BuildContext sheetContext, GoRouter router, String route) {
    Navigator.pop(sheetContext);
    router.push(route);
  }

  static Future<void> payments(
    BuildContext context, {
    required String title,
    required List<InsightsPayment> payments,
    String? note,
  }) {
    final router = GoRouter.of(context);
    final total = payments.fold<double>(0, (sum, p) => sum + p.amount);
    return XDialogs.sheet(
      context,
      title: title,
      child: Builder(
        builder: (sheetContext) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${payments.length} payment${payments.length == 1 ? '' : 's'} · ${XHelperFunctions.formatRupees(total)}'
              '${note == null ? '' : '\n$note'}',
              style: Theme.of(sheetContext).textTheme.labelMedium,
            ),
            if (payments.isEmpty) _empty(sheetContext),
            for (final p in payments)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: (p.isNew ? XColors.members : XColors.primary).withValues(alpha: 0.15),
                  child: Icon(p.isNew ? Iconsax.user_add : Iconsax.repeat, size: 18),
                ),
                title: Text(p.memberName, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  [
                    XHelperFunctions.formatInIndia(p.paidAt, 'dd MMM, hh:mm a'),
                    p.isNew ? 'New' : 'Renewal',
                    p.method.label,
                    if (p.shifts.isNotEmpty) p.shifts.join(', '),
                  ].join(' · '),
                ),
                trailing: Text(XHelperFunctions.formatRupees(p.amount)),
                onTap: p.memberId == null ? null : () => _open(sheetContext, router, XRoutes.member(p.memberId!)),
              ),
          ],
        ),
      ),
    );
  }

  static Future<void> expenses(BuildContext context, {required String title, required List<InsightsExpense> items}) {
    final router = GoRouter.of(context);
    final total = items.fold<double>(0, (sum, e) => sum + e.amount);
    return XDialogs.sheet(
      context,
      title: title,
      child: Builder(
        builder: (sheetContext) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${items.length} entr${items.length == 1 ? 'y' : 'ies'} · ${XHelperFunctions.formatRupees(total)}',
              style: Theme.of(sheetContext).textTheme.labelMedium,
            ),
            if (items.isEmpty) _empty(sheetContext),
            for (final e in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: XColors.expired.withValues(alpha: 0.15),
                  child: Icon(e.isSalary ? Iconsax.user_tag : Iconsax.wallet_minus, size: 18),
                ),
                title: Text(
                  e.isSalary ? (e.note ?? e.category) : e.category,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    XHelperFunctions.getFormattedDate(e.date),
                    if (!e.isSalary && (e.note ?? '').isNotEmpty) e.note!,
                  ].join(' · '),
                ),
                trailing: Text(XHelperFunctions.formatRupees(e.amount)),
                onTap: () => _open(sheetContext, router, XRoutes.expenses),
              ),
          ],
        ),
      ),
    );
  }

  static Future<void> members(
    BuildContext context, {
    required String title,
    required List<InsightsMember> members,
    String? note,
    String Function(InsightsMember m)? subtitle,
  }) {
    final router = GoRouter.of(context);
    return XDialogs.sheet(
      context,
      title: title,
      child: Builder(
        builder: (sheetContext) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${members.length} member${members.length == 1 ? '' : 's'}${note == null ? '' : ' · $note'}',
              style: Theme.of(sheetContext).textTheme.labelMedium,
            ),
            if (members.isEmpty) _empty(sheetContext),
            for (final m in members)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: XColors.primary.withValues(alpha: 0.15),
                  child: Text(
                    m.memberName.isEmpty ? '?' : m.memberName[0].toUpperCase(),
                    style: const TextStyle(color: XColors.primary, fontWeight: FontWeight.bold),
                  ),
                ),
                title: Text(m.memberName, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: subtitle == null ? null : Text(subtitle(m)),
                trailing: const Icon(Iconsax.arrow_right_3, size: 16),
                onTap: () => _open(sheetContext, router, XRoutes.member(m.memberId)),
              ),
          ],
        ),
      ),
    );
  }

  static Future<void> seats(
    BuildContext context, {
    required String title,
    required List<InsightsSeat> seats,
    String? note,
  }) {
    final router = GoRouter.of(context);
    return XDialogs.sheet(
      context,
      title: title,
      child: Builder(
        builder: (sheetContext) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (note != null) Text(note, style: Theme.of(sheetContext).textTheme.labelMedium),
            if (seats.isEmpty) _empty(sheetContext),
            for (final s in seats)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: (s.memberId == null ? XColors.success : XColors.pending).withValues(alpha: 0.15),
                  child: Text(s.seatLabel, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
                title: Text(s.memberName ?? 'Seat ${s.seatLabel} · Free'),
                subtitle: Text(
                  s.memberId == null ? 'Tap to open the seat' : 'Seat ${s.seatLabel} · tap to open the member',
                ),
                trailing: const Icon(Iconsax.arrow_right_3, size: 16),
                onTap: () => _open(
                  sheetContext,
                  router,
                  s.memberId == null ? XRoutes.seat(s.seatId) : XRoutes.member(s.memberId!),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
