import 'package:flutter/material.dart';

import '../../../shared/widgets/coming_soon.dart';

class InsightsScreen extends StatelessWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context) => const ComingSoonScreen(
        title: 'Insights',
        icon: Icons.insights_outlined,
      );
}
