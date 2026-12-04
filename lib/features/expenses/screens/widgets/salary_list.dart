import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/animations/animations.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../../utils/validators/validation.dart';
import '../../../library/controllers/library_controller.dart';
import '../../controllers/expense_controller.dart';
import '../../models/expense_models.dart';
import '../../models/expense_overview.dart';

/// -- Staff salary records (name, join date, salary, paid-up-to date; not linked to staff logins), with a dashboard:
/// monthly salary bill, paid this month, who is due and for how long, "Pay all due", and each person's history.
class XSalaryList extends ConsumerWidget {
  const XSalaryList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider)!;
    final staff = ref.watch(salaryStaffProvider);
    final payments = ref.watch(salaryPaymentsProvider).value ?? const <ExpenseModel>[];
    final canEdit = library.can(StaffPermission.manageExpenses) && library.isActive;
    final textTheme = Theme.of(context).textTheme;
    final today = XHelperFunctions.todayInIndia();

    return Scaffold(
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              heroTag: 'add-salary-staff',
              onPressed: () => _edit(context, null),
              icon: const Icon(Iconsax.user_add),
              label: const Text('Add staff'),
            )
          : null,
      body: XAsyncView<List<SalaryStaffModel>>(
        value: staff,
        onRetry: () => ref.invalidate(salaryStaffProvider),
        builder: (list) {
          if (list.isEmpty) {
            return const XEmptyState(
              icon: Iconsax.profile_2user,
              title: 'No staff salaries',
              subTitle: 'Add staff to track salary and the date it is paid up to.',
            );
          }
          final overview = SalaryOverview.from(list, payments, today);
          String money(double v) => XHelperFunctions.formatRupees(v.round());

          return ListView(
            padding: const EdgeInsets.fromLTRB(XSizes.defaultSpace, XSizes.defaultSpace, XSizes.defaultSpace, 96),
            children: [
              /// Dashboard
              XFadeSlideIn(
                child: XRoundedContainer(
                  backgroundColor: XColors.pending.withValues(alpha: 0.10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _Figure(label: 'Salary bill / month', value: overview.monthlyBill, format: money),
                          ),
                          Expanded(
                            child: _Figure(label: 'Paid this month', value: overview.paidThisMonth, format: money),
                          ),
                        ],
                      ),
                      const SizedBox(height: XSizes.sm),
                      Row(
                        children: [
                          Icon(
                            overview.due.isEmpty ? Iconsax.tick_circle : Iconsax.warning_2,
                            size: 18,
                            color: overview.due.isEmpty ? XColors.success : XColors.warning,
                          ),
                          const SizedBox(width: XSizes.xs),
                          Expanded(
                            child: Text(
                              overview.due.isEmpty
                                  ? 'Everyone is paid'
                                  : '${overview.due.length} due · ${money(overview.dueAmount)} for a month',
                              style: textTheme.titleSmall,
                            ),
                          ),
                        ],
                      ),
                      if (canEdit && overview.due.isNotEmpty) ...[
                        const SizedBox(height: XSizes.sm),
                        XAsyncButton(
                          key: const ValueKey('pay_all_due'),
                          label: 'Pay all due (${overview.due.length})',
                          icon: Iconsax.money_send,
                          errorTitle: 'Could not pay',
                          onPressed: () => _payAllDue(context, ref, overview.due),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: XSizes.spaceBtwItems),

              /// Staff (those due first)
              for (final (i, s) in [...overview.due, ...list.where((s) => !s.isDue)].indexed) ...[
                XFadeSlideIn(
                  delay: Duration(milliseconds: 60 * (i + 1).clamp(1, 8)),
                  child: InkWell(
                    onTap: () => _history(context, s, overview.historyOf(s)),
                    borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
                    child: XRoundedContainer(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(s.name, style: textTheme.titleLarge)),
                              XStatusChip(
                                label: !s.isDue
                                    ? 'Paid'
                                    : s.daysDue(today) == 0
                                    ? 'Due today'
                                    : 'Due ${s.daysDue(today)} day${s.daysDue(today) == 1 ? '' : 's'}',
                                color: !s.isDue
                                    ? XColors.success
                                    : (s.daysDue(today) > 7 ? XColors.error : XColors.warning),
                              ),
                            ],
                          ),
                          Text(
                            '${money(s.monthlySalary)} / month · joined ${XHelperFunctions.getFormattedDate(s.joinDate)}',
                            style: textTheme.labelMedium,
                          ),
                          Text(
                            s.paidUpTo == null
                                ? 'Not paid yet'
                                : 'Paid up to ${XHelperFunctions.getFormattedDate(s.paidUpTo!)}',
                            style: textTheme.bodyMedium,
                          ),
                          Text(
                            '${overview.historyOf(s).length} payment${overview.historyOf(s).length == 1 ? '' : 's'} · tap for history',
                            style: textTheme.labelSmall,
                          ),
                          if (canEdit)
                            Row(
                              children: [
                                // Shrinks on narrow phones instead of pushing Edit / Delete off the card.
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton.icon(
                                      onPressed: () => _pay(context, ref, s),
                                      icon: const Icon(Iconsax.money_send),
                                      label: const Text('Pay salary', maxLines: 1, overflow: TextOverflow.ellipsis),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Edit',
                                  onPressed: () => _edit(context, s),
                                  icon: const Icon(Iconsax.edit),
                                ),
                                IconButton(
                                  tooltip: 'Delete',
                                  onPressed: () async {
                                    final ok = await XDialogs.confirm(
                                      context,
                                      title: 'Delete ${s.name}?',
                                      message: 'The salary record is removed. Salary expenses already saved stay.',
                                    );
                                    if (ok) {
                                      await xRun(
                                        () => ref.read(expenseControllerProvider).deleteSalaryStaff(s.id),
                                        success: 'Deleted',
                                      );
                                    }
                                  },
                                  icon: const Icon(Iconsax.trash, color: XColors.error),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: XSizes.sm),
              ],
            ],
          );
        },
      ),
    );
  }

  /// Pays one month to everyone who is due, after a confirmation.
  Future<void> _payAllDue(BuildContext context, WidgetRef ref, List<SalaryStaffModel> due) async {
    final total = due.fold<double>(0, (sum, s) => sum + s.monthlySalary);
    final ok = await XDialogs.confirm(
      context,
      title: 'Pay 1 month to ${due.length} staff?',
      message: 'Total ${XHelperFunctions.formatRupees(total)}. Each payment is added to expenses.',
      confirmLabel: 'Pay all',
      destructive: false,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final s in due) Text('• ${s.name} · ${XHelperFunctions.formatRupees(s.monthlySalary)}')],
      ),
    );
    if (!ok) return;
    final controller = ref.read(expenseControllerProvider);
    for (final s in due) {
      await controller.paySalary(s.id, 1);
    }
    XLoaders.successSnackBar(title: 'Salaries paid', message: '${due.length} staff · added to expenses');
  }

  /// Salary payments of one staff member.
  Future<void> _history(BuildContext context, SalaryStaffModel s, List<ExpenseModel> history) {
    final total = history.fold<double>(0, (sum, p) => sum + p.amount);
    return XDialogs.sheet(
      context,
      title: '${s.name} · salary history',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${history.length} payment${history.length == 1 ? '' : 's'} · ${XHelperFunctions.formatRupees(total)}',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          if (history.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: XSizes.md),
              child: Text('No salary paid yet.'),
            ),
          for (final p in history)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: XColors.pending.withValues(alpha: 0.15),
                child: const Icon(Iconsax.money_send, color: XColors.pending, size: 18),
              ),
              title: Text(XHelperFunctions.formatRupees(p.amount)),
              subtitle: Text(
                [
                  XHelperFunctions.getFormattedDate(p.spentOn),
                  if ((p.notes ?? '').contains(', ')) p.notes!.substring(p.notes!.indexOf(', ') + 2),
                ].join(' · '),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _pay(BuildContext context, WidgetRef ref, SalaryStaffModel s) async {
    final months = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('Pay salary to ${s.name}'),
        children: [
          for (final m in [1, 2, 3])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, m),
              child: Text('$m month${m == 1 ? '' : 's'} · ${XHelperFunctions.formatRupees(s.monthlySalary * m)}'),
            ),
        ],
      ),
    );
    if (months == null) return;
    await xRun(() async {
      final paidUpTo = await ref.read(expenseControllerProvider).paySalary(s.id, months);
      XLoaders.successSnackBar(
        title: 'Salary paid',
        message: paidUpTo == null
            ? ''
            : 'Paid up to ${XHelperFunctions.getFormattedDate(paidUpTo)}. Added to expenses.',
      );
    }, errorTitle: 'Could not pay');
  }

  Future<void> _edit(BuildContext context, SalaryStaffModel? staff) {
    return XDialogs.sheet(
      context,
      title: staff == null ? 'Add staff' : 'Edit staff',
      child: _SalaryStaffForm(staff: staff),
    );
  }
}

class _SalaryStaffForm extends ConsumerStatefulWidget {
  const _SalaryStaffForm({this.staff});

  final SalaryStaffModel? staff;

  @override
  ConsumerState<_SalaryStaffForm> createState() => _SalaryStaffFormState();
}

class _SalaryStaffFormState extends ConsumerState<_SalaryStaffForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.staff?.name);
  late final _salary = TextEditingController(text: widget.staff?.monthlySalary.toStringAsFixed(0));
  late DateTime _joinDate = widget.staff?.joinDate ?? XHelperFunctions.todayInIndia();

  @override
  void dispose() {
    _name.dispose();
    _salary.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            validator: (v) => XValidator.validateEmptyText('Name', v),
            decoration: const InputDecoration(prefixIcon: Icon(Iconsax.user), labelText: 'Name'),
          ),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          XDateField(label: 'Join date', date: _joinDate, onChanged: (d) => setState(() => _joinDate = d)),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          TextFormField(
            controller: _salary,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            validator: (v) => XValidator.validateAmount('Salary', v, allowZero: true),
            decoration: const InputDecoration(
              prefixIcon: Icon(Iconsax.money_send),
              prefixText: '₹ ',
              labelText: 'Salary per month',
            ),
          ),
          const SizedBox(height: XSizes.spaceBtwSections),
          XAsyncButton(
            label: 'Save',
            onPressed: () async {
              if (!_formKey.currentState!.validate()) return;
              await ref
                  .read(expenseControllerProvider)
                  .saveSalaryStaff(
                    id: widget.staff?.id,
                    name: _name.text,
                    joinDate: _joinDate,
                    monthlySalary: double.parse(_salary.text),
                  );
              XLoaders.successSnackBar(title: 'Saved');
              if (context.mounted) Navigator.pop(context);
            },
          ),
        ],
      ),
    );
  }
}

/// -- A labelled amount that counts up.
class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value, required this.format});

  final String label;
  final double value;
  final String Function(double) format;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: textTheme.labelMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
        FittedBox(
          child: XCountUp(value: value, format: format, style: textTheme.headlineSmall),
        ),
      ],
    );
  }
}
