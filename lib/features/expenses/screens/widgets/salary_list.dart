import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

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

/// -- Staff salary records (name, join date, salary, paid-up-to date). Not linked to staff logins.
class XSalaryList extends ConsumerWidget {
  const XSalaryList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider)!;
    final staff = ref.watch(salaryStaffProvider);
    final canEdit = library.can(StaffPermission.manageExpenses) && library.isActive;
    final textTheme = Theme.of(context).textTheme;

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
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(XSizes.defaultSpace, XSizes.defaultSpace, XSizes.defaultSpace, 96),
            itemCount: list.length,
            separatorBuilder: (_, _) => const SizedBox(height: XSizes.sm),
            itemBuilder: (context, index) {
              final s = list[index];
              return XRoundedContainer(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(s.name, style: textTheme.titleLarge)),
                        XStatusChip(
                          label: s.isDue ? 'Salary due' : 'Paid',
                          color: s.isDue ? XColors.warning : XColors.success,
                        ),
                      ],
                    ),
                    Text(
                      '${XHelperFunctions.formatRupees(s.monthlySalary)} / month · joined ${XHelperFunctions.getFormattedDate(s.joinDate)}',
                      style: textTheme.labelMedium,
                    ),
                    Text(
                      s.paidUpTo == null
                          ? 'Not paid yet'
                          : 'Paid up to ${XHelperFunctions.getFormattedDate(s.paidUpTo!)}',
                      style: textTheme.bodyMedium,
                    ),
                    if (canEdit)
                      Row(
                        children: [
                          TextButton.icon(
                            onPressed: () => _pay(context, ref, s),
                            icon: const Icon(Iconsax.money_send),
                            label: const Text('Pay salary'),
                          ),
                          const Spacer(),
                          IconButton(onPressed: () => _edit(context, s), icon: const Icon(Iconsax.edit)),
                          IconButton(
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
              );
            },
          );
        },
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
