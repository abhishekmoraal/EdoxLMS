import 'package:flutter/material.dart';

import '../../../shared/widgets/coming_soon.dart';

class ExpensesScreen extends StatelessWidget {
  const ExpensesScreen({super.key});

  @override
  Widget build(BuildContext context) => const ComingSoonScreen(
        title: 'Expenses',
        icon: Icons.account_balance_wallet_outlined,
      );
}
