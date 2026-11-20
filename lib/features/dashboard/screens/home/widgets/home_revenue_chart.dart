import 'package:flutter/material.dart';

import '../../../../../common/widgets/charts/bar_chart.dart';
import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../models/dashboard_models.dart';

/// -- Revenue of this month (highlighted) against the previous months.
class XHomeRevenueChart extends StatelessWidget {
  const XHomeRevenueChart({super.key, required this.months});

  final List<MonthAmount> months;

  @override
  Widget build(BuildContext context) {
    return XRoundedContainer(
      child: XBarChart(
        groups: [for (final m in months) XBarGroup(label: m.shortLabel, value: m.amount)],
      ),
    );
  }
}
