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

/// -- Expenses of a month: total by category, list, add / edit / delete.
class XExpenseList extends ConsumerStatefulWidget {
  const XExpenseList({super.key});

  @override
  ConsumerState<XExpenseList> createState() => _XExpenseListState();
}

class _XExpenseListState extends ConsumerState<XExpenseList> {
  late DateTime _month = DateTime(XHelperFunctions.todayInIndia().year, XHelperFunctions.todayInIndia().month);

  void _shiftMonth(int by) => setState(() => _month = DateTime(_month.year, _month.month + by));

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(currentLibraryProvider)!;
    final expenses = ref.watch(expensesProvider(_month));
    final textTheme = Theme.of(context).textTheme;
    final canEdit = library.can(StaffPermission.manageExpenses) && library.isActive;

    return Scaffold(
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              heroTag: 'add-expense',
              onPressed: () => _edit(context, null),
              icon: const Icon(Iconsax.add),
              label: const Text('Add expense'),
            )
          : null,
      body: XAsyncView<List<ExpenseModel>>(
        value: expenses,
        onRetry: () => ref.invalidate(expensesProvider(_month)),
        builder: (list) {
          final total = list.fold<double>(0, (sum, e) => sum + e.amount);
          final byCategory = <String, double>{};
          for (final e in list) {
            byCategory[e.category] = (byCategory[e.category] ?? 0) + e.amount;
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(XSizes.defaultSpace, XSizes.sm, XSizes.defaultSpace, 96),
            children: [
              /// Month
              Row(
                children: [
                  IconButton(onPressed: () => _shiftMonth(-1), icon: const Icon(Iconsax.arrow_left_2)),
                  Expanded(
                    child: Text(
                      XHelperFunctions.getFormattedDate(_month, format: 'MMMM yyyy'),
                      textAlign: TextAlign.center,
                      style: textTheme.headlineSmall,
                    ),
                  ),
                  IconButton(onPressed: () => _shiftMonth(1), icon: const Icon(Iconsax.arrow_right_3)),
                ],
              ),
              const SizedBox(height: XSizes.sm),

              /// Total
              XRoundedContainer(
                backgroundColor: XColors.expired.withValues(alpha: 0.12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Total expenses', style: textTheme.labelMedium),
                    Text(XHelperFunctions.formatRupees(total), style: textTheme.headlineMedium),
                    if (byCategory.isNotEmpty) ...[
                      const SizedBox(height: XSizes.sm),
                      Wrap(
                        spacing: XSizes.sm,
                        runSpacing: XSizes.xs,
                        children: [
                          for (final entry in byCategory.entries)
                            XStatusChip(
                              label: '${entry.key}: ${XHelperFunctions.formatRupees(entry.value)}',
                              color: XColors.expired,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: XSizes.spaceBtwItems),

              if (list.isEmpty) const XEmptyState(icon: Iconsax.wallet_2, title: 'No expenses this month'),
              for (final expense in list)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(child: Icon(Iconsax.receipt_minus)),
                  title: Text('${expense.category} · ${XHelperFunctions.formatRupees(expense.amount)}'),
                  subtitle: Text(
                    [
                      XHelperFunctions.getFormattedDate(expense.spentOn),
                      if (expense.notes != null) expense.notes!,
                    ].join(' · '),
                  ),
                  onTap: canEdit ? () => _edit(context, expense) : null,
                  trailing: canEdit
                      ? IconButton(
                          icon: const Icon(Iconsax.trash, color: XColors.error),
                          onPressed: () async {
                            final ok = await XDialogs.confirm(
                              context,
                              title: 'Delete this expense?',
                              message: '${expense.category}, ${XHelperFunctions.formatRupees(expense.amount)}',
                            );
                            if (ok) {
                              await xRun(
                                () => ref.read(expenseControllerProvider).deleteExpense(expense.id),
                                success: 'Expense deleted',
                              );
                            }
                          },
                        )
                      : null,
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _edit(BuildContext context, ExpenseModel? expense) {
    return XDialogs.sheet(
      context,
      title: expense == null ? 'Add expense' : 'Edit expense',
      child: _ExpenseForm(expense: expense),
    );
  }
}

class _ExpenseForm extends ConsumerStatefulWidget {
  const _ExpenseForm({this.expense});

  final ExpenseModel? expense;

  @override
  ConsumerState<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends ConsumerState<_ExpenseForm> {
  final _formKey = GlobalKey<FormState>();
  late final _amount = TextEditingController(text: widget.expense?.amount.toStringAsFixed(0));
  late final _notes = TextEditingController(text: widget.expense?.notes);
  late String? _category = widget.expense?.category;
  late DateTime _date = widget.expense?.spentOn ?? XHelperFunctions.todayInIndia();

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _addCategory() async {
    final name = TextEditingController();
    final added = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New category'),
        content: TextField(
          controller: name,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, name.text.trim()), child: const Text('Add')),
        ],
      ),
    );
    if (added == null || added.isEmpty) return;
    final ok = await xRun(() => ref.read(expenseControllerProvider).addCategory(added), errorTitle: 'Could not add');
    if (ok) setState(() => _category = added);
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(expenseCategoryNamesProvider);
    final options = {...categories, ?_category}.toList();
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _category,
                  isExpanded: true,
                  decoration: const InputDecoration(prefixIcon: Icon(Iconsax.category), labelText: 'Category'),
                  items: [for (final c in options) DropdownMenuItem(value: c, child: Text(c))],
                  validator: (v) => v == null ? 'Choose a category.' : null,
                  onChanged: (value) => setState(() => _category = value),
                ),
              ),
              IconButton(tooltip: 'New category', onPressed: _addCategory, icon: const Icon(Iconsax.add_square)),
            ],
          ),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          TextFormField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            validator: (v) => XValidator.validateAmount('Amount', v),
            decoration: const InputDecoration(
              prefixIcon: Icon(Iconsax.money_send),
              prefixText: '₹ ',
              labelText: 'Amount',
            ),
          ),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          XDateField(label: 'Date', date: _date, onChanged: (d) => setState(() => _date = d)),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          TextFormField(
            controller: _notes,
            decoration: const InputDecoration(prefixIcon: Icon(Iconsax.note), labelText: 'Notes (optional)'),
          ),
          const SizedBox(height: XSizes.spaceBtwSections),
          XAsyncButton(
            label: 'Save expense',
            onPressed: () async {
              if (!_formKey.currentState!.validate()) return;
              await ref
                  .read(expenseControllerProvider)
                  .saveExpense(
                    id: widget.expense?.id,
                    category: _category!,
                    amount: double.parse(_amount.text),
                    spentOn: _date,
                    notes: _notes.text,
                  );
              XLoaders.successSnackBar(title: 'Expense saved');
              if (context.mounted) Navigator.pop(context);
            },
          ),
        ],
      ),
    );
  }
}
