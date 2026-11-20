import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../common/widgets/appbar/appbar.dart';
import '../../../common/widgets/loaders/async_view.dart';
import '../../../utils/constants/enums.dart';
import '../../library/controllers/library_controller.dart';
import 'widgets/expense_list.dart';
import 'widgets/salary_list.dart';

/// -- Expenses (preset + custom categories) and staff salaries.
class ExpensesScreen extends ConsumerWidget {
  const ExpensesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider)!;
    if (!library.can(StaffPermission.manageExpenses) && !library.isReadOnly) {
      return const Scaffold(
        appBar: XAppBar(title: Text('Expenses')),
        body: XEmptyState(
          icon: Iconsax.lock,
          title: 'Expenses are for the owner',
          subTitle: 'Ask the owner for access.',
        ),
      );
    }
    return const DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: XAppBar(title: Text('Expenses')),
        body: Column(
          children: [
            TabBar(
              tabs: [
                Tab(text: 'Expenses'),
                Tab(text: 'Staff salaries'),
              ],
            ),
            Expanded(child: TabBarView(children: [XExpenseList(), XSalaryList()])),
          ],
        ),
      ),
    );
  }
}
