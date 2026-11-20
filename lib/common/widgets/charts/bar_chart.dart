import 'package:flutter/material.dart';

import '../../../utils/constants/colors.dart';
import '../../../utils/constants/sizes.dart';
import '../../../utils/helpers/helper_function.dart';

/// -- One group of bars (a month): a main value and an optional second value.
class XBarGroup {
  const XBarGroup({required this.label, required this.value, this.secondValue});

  final String label;
  final double value;
  final double? secondValue;
}

/// -- Simple bar chart (e.g. revenue this month vs previous months, income vs expenses).
/// The last group is highlighted. Amounts are shown in rupees above the bars.
class XBarChart extends StatelessWidget {
  const XBarChart({
    super.key,
    required this.groups,
    this.color = XColors.primary,
    this.secondColor = XColors.expired,
    this.legend,
    this.height = 180,
  });

  final List<XBarGroup> groups;
  final Color color, secondColor;

  /// Labels of the two series, shown under the chart.
  final (String, String)? legend;
  final double height;

  String _short(double value) {
    if (value >= 100000) return '₹${(value / 100000).toStringAsFixed(1)}L';
    if (value >= 1000) return '₹${(value / 1000).toStringAsFixed(1)}k';
    return XHelperFunctions.formatRupees(value.round());
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final maxValue = groups.fold<double>(1, (max, g) {
      final top = g.secondValue == null ? g.value : (g.value > g.secondValue! ? g.value : g.secondValue!);
      return top > max ? top : max;
    });
    final barArea = height - 40;

    Widget bar(double value, Color barColor, double opacity) => Expanded(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value / maxValue),
        duration: const Duration(milliseconds: 600),
        curve: Curves.easeOutCubic,
        builder: (context, fraction, _) => Container(
          height: (barArea * fraction).clamp(2, barArea),
          margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            color: barColor.withValues(alpha: opacity),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
          ),
        ),
      ),
    );

    return Column(
      children: [
        SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < groups.length; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: XSizes.xs),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        FittedBox(child: Text(_short(groups[i].value), style: textTheme.labelMedium)),
                        const SizedBox(height: XSizes.xs),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            bar(groups[i].value, color, i == groups.length - 1 ? 1 : 0.45),
                            if (groups[i].secondValue != null)
                              bar(groups[i].secondValue!, secondColor, i == groups.length - 1 ? 1 : 0.45),
                          ],
                        ),
                        const SizedBox(height: XSizes.xs),
                        Text(groups[i].label, style: textTheme.labelMedium),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (legend != null) ...[
          const SizedBox(height: XSizes.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _Legend(color: color, label: legend!.$1),
              const SizedBox(width: XSizes.md),
              _Legend(color: secondColor, label: legend!.$2),
            ],
          ),
        ],
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: XSizes.xs),
        Text(label, style: Theme.of(context).textTheme.labelMedium),
      ],
    );
  }
}
