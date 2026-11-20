import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../common/widgets/coming_soon/coming_soon.dart';

class ExpensesScreen extends StatelessWidget {
  const ExpensesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const XComingSoonScreen(title: 'Expenses', icon: Iconsax.wallet_2);
  }
}
