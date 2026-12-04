import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/animations/animations.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/charts/bar_chart.dart';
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
import '../../../insights/models/insights_report.dart';
import '../../../insights/screens/widgets/insights_widgets.dart';
import '../../../library/controllers/library_controller.dart';
import '../../controllers/expense_controller.dart';
import '../../models/expense_models.dart';
import '../../models/expense_overview.dart';

/// -- Expenses of a month: total and change against last month, category bars, 6-month trend (all tappable), then
/// search, category filter, sort, and the list grouped by day with day totals. Add / edit / delete.
class XExpenseList extends ConsumerStatefulWidget {
  const XExpenseList({super.key});

  @override
  ConsumerState<XExpenseList> createState() => _XExpenseListState();
}

class _XExpenseListState extends ConsumerState<XExpenseList> {
  final _today = XHelperFunctions.todayInIndia();
  late DateTime _month = DateTime(_today.year, _today.month);
  final _search = TextEditingController();
  ExpenseFilter _filter = const ExpenseFilter();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setMonth(DateTime month) => setState(() {
    _month = DateTime(month.year, month.month);
    _filter = ExpenseFilter(query: _filter.query, sort: _filter.sort); // categories differ per month
  });

  void _setCategory(String? category) =>
      setState(() => _filter = ExpenseFilter(query: _filter.query, category: category, sort: _filter.sort));

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(currentLibraryProvider)!;
    final months = ref.watch(expenseMonthsProvider(_month));
    final textTheme = Theme.of(context).textTheme;
    final canEdit = library.can(StaffPermission.manageExpenses) && library.isActive;
    final isThisMonth = _month.year == _today.year && _month.month == _today.month;

    return Scaffold(
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              heroTag: 'add-expense',
              onPressed: () => _edit(context, null),
              icon: const Icon(Iconsax.add),
              label: const Text('Add expense'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(expenseMonthsProvider(_month).future),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(XSizes.defaultSpace, XSizes.sm, XSizes.defaultSpace, 96),
          children: [
            /// Month
            Row(
              children: [
                IconButton(
                  tooltip: 'Previous month',
                  onPressed: () => _setMonth(DateTime(_month.year, _month.month - 1)),
                  icon: const Icon(Iconsax.arrow_left_2),
                ),
                Expanded(
                  child: Text(
                    XHelperFunctions.getFormattedDate(_month, format: 'MMMM yyyy'),
                    textAlign: TextAlign.center,
                    style: textTheme.headlineSmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Next month',
                  onPressed: isThisMonth ? null : () => _setMonth(DateTime(_month.year, _month.month + 1)),
                  icon: const Icon(Iconsax.arrow_right_3),
                ),
              ],
            ),
            const SizedBox(height: XSizes.sm),
            XAsyncView<List<ExpenseModel>>(
              value: months,
              onRetry: () => ref.invalidate(expenseMonthsProvider(_month)),
              builder: (all) => _body(context, all, canEdit),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, List<ExpenseModel> all, bool canEdit) {
    final textTheme = Theme.of(context).textTheme;
    final summary = ExpenseSummary.from(all, _month);
    final monthList = all.where((e) => e.spentOn.year == _month.year && e.spentOn.month == _month.month).toList();
    final shown = _filter.apply(monthList);
    final change = insightsChange(summary.total, summary.previousTotal);
    final previousName = XHelperFunctions.getFormattedDate(DateTime(_month.year, _month.month - 1), format: 'MMM');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        /// Total, change and categories
        XFadeSlideIn(
          child: XRoundedContainer(
            backgroundColor: XColors.expired.withValues(alpha: 0.10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Total expenses', style: textTheme.labelMedium)),
                    if (change != null)
                      XStatusChip(
                        label: '$change vs $previousName',
                        // More spending is shown in red.
                        color: change.startsWith('−') ? XColors.success : XColors.error,
                      ),
                  ],
                ),
                XCountUp(
                  value: summary.total,
                  format: (v) => XHelperFunctions.formatRupees(v.round()),
                  style: textTheme.headlineMedium,
                ),
                Text(
                  '$previousName: ${XHelperFunctions.formatRupees(summary.previousTotal)}'
                  ' · ${monthList.length} entr${monthList.length == 1 ? 'y' : 'ies'}',
                  style: textTheme.labelMedium,
                ),
                if (summary.byCategory.isNotEmpty) ...[
                  const SizedBox(height: XSizes.sm),
                  for (final (category, amount, count) in summary.byCategory)
                    XInsightBarRow(
                      label: _filter.category == category ? '✓ $category' : category,
                      value: XHelperFunctions.formatRupees(amount),
                      detail: '$count×',
                      fraction: summary.total == 0 ? 0 : amount / summary.total,
                      color: XColors.expired,
                      onTap: () => _setCategory(_filter.category == category ? null : category),
                    ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: XSizes.spaceBtwItems),

        /// 6-month trend
        XFadeSlideIn(
          delay: const Duration(milliseconds: 80),
          child: XRoundedContainer(
            child: Column(
              children: [
                Text('Last 6 months', style: textTheme.titleSmall),
                const SizedBox(height: XSizes.sm),
                XBarChart(
                  color: XColors.expired,
                  height: 150,
                  groups: [
                    for (final (m, total) in summary.months)
                      XBarGroup(
                        label: XHelperFunctions.getFormattedDate(m, format: 'MMM'),
                        value: total,
                      ),
                  ],
                  onTap: (i) => _setMonth(summary.months[i].$1),
                ),
                Text('Tap a month to see it', style: textTheme.labelSmall),
              ],
            ),
          ),
        ),
        const SizedBox(height: XSizes.spaceBtwSections),

        /// Search and sort
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('expense_search'),
                controller: _search,
                onChanged: (q) =>
                    setState(() => _filter = ExpenseFilter(query: q, category: _filter.category, sort: _filter.sort)),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Iconsax.search_normal),
                  hintText: 'Search notes, category or amount',
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear',
                          onPressed: () => setState(() {
                            _search.clear();
                            _filter = ExpenseFilter(category: _filter.category, sort: _filter.sort);
                          }),
                          icon: const Icon(Icons.close),
                        ),
                ),
              ),
            ),
            const SizedBox(width: XSizes.xs),
            PopupMenuButton<ExpenseSort>(
              tooltip: 'Sort',
              initialValue: _filter.sort,
              icon: const Icon(Iconsax.sort),
              onSelected: (sort) =>
                  setState(() => _filter = ExpenseFilter(query: _filter.query, category: _filter.category, sort: sort)),
              itemBuilder: (_) => const [
                PopupMenuItem(value: ExpenseSort.newest, child: Text('Newest first')),
                PopupMenuItem(value: ExpenseSort.highest, child: Text('Highest amount first')),
              ],
            ),
          ],
        ),

        /// Category filter
        if (summary.byCategory.isNotEmpty) ...[
          const SizedBox(height: XSizes.sm),
          Wrap(
            spacing: XSizes.sm,
            runSpacing: XSizes.xs,
            children: [
              ChoiceChip(
                label: const Text('All'),
                selected: _filter.category == null,
                onSelected: (_) => _setCategory(null),
              ),
              for (final (category, _, _) in summary.byCategory)
                ChoiceChip(
                  label: Text(category),
                  selected: _filter.category == category,
                  onSelected: (_) => _setCategory(_filter.category == category ? null : category),
                ),
            ],
          ),
        ],
        const SizedBox(height: XSizes.spaceBtwItems),

        /// List: by day (newest first), or by amount
        if (monthList.isEmpty)
          const XEmptyState(icon: Iconsax.wallet_2, title: 'No expenses this month')
        else if (shown.isEmpty)
          Column(
            children: [
              const XEmptyState(icon: Iconsax.search_normal, title: 'No expenses match'),
              TextButton(
                onPressed: () => setState(() {
                  _search.clear();
                  _filter = ExpenseFilter(sort: _filter.sort);
                }),
                child: const Text('Clear search and filter'),
              ),
            ],
          )
        else if (_filter.sort == ExpenseSort.highest)
          for (final e in shown) _tile(context, e, canEdit)
        else
          for (final day in ExpenseDay.group(shown)) ...[
            Padding(
              padding: const EdgeInsets.only(top: XSizes.sm, bottom: XSizes.xs),
              child: Row(
                children: [
                  Expanded(child: Text(day.label(_today), style: textTheme.titleSmall)),
                  Text(XHelperFunctions.formatRupees(day.total), style: textTheme.titleSmall),
                ],
              ),
            ),
            for (final e in day.expenses) _tile(context, e, canEdit),
          ],
      ],
    );
  }

  Widget _tile(BuildContext context, ExpenseModel expense, bool canEdit) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: XColors.expired.withValues(alpha: 0.15),
        child: Icon(expense.isSalary ? Iconsax.user_tag : Iconsax.receipt_minus, color: XColors.expired),
      ),
      title: Text('${expense.category} · ${XHelperFunctions.formatRupees(expense.amount)}'),
      subtitle: Text(
        [XHelperFunctions.getFormattedDate(expense.spentOn), if (expense.notes != null) expense.notes!].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: canEdit ? () => _edit(context, expense) : null,
      trailing: canEdit
          ? IconButton(
              tooltip: 'Delete',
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
