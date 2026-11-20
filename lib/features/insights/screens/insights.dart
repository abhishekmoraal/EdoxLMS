import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../common/widgets/coming_soon/coming_soon.dart';

class InsightsScreen extends StatelessWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const XComingSoonScreen(title: 'Insights', icon: Iconsax.chart_2);
  }
}
