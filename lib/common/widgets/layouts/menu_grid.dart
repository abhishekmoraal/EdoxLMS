import 'package:flutter/material.dart';

import '../../../utils/constants/sizes.dart';
import '../custom_shapes/containers/rounded_container.dart';

/// -- One card of an [XMenuGrid].
class XMenuGridItem {
  const XMenuGridItem({
    required this.icon,
    required this.title,
    required this.subTitle,
    required this.color,
    required this.onTap,
    this.key,
  });

  final IconData icon;
  final String title, subTitle;
  final Color color;
  final VoidCallback onTap;
  final Key? key;
}

/// -- Menu cards in a grid: 2 per row on phones, more on wider screens (Manage tab, Administration).
class XMenuGrid extends StatelessWidget {
  const XMenuGrid({super.key, required this.items, this.scrollable = false, this.padding = EdgeInsets.zero});

  final List<XMenuGridItem> items;

  /// The grid scrolls itself (a whole screen); otherwise it sits inside another list.
  final bool scrollable;
  final EdgeInsetsGeometry padding;

  /// Card width that sets the number of columns (at least 2).
  static const double tileWidth = 190;

  /// Card height: icon, a title of up to 2 lines and a description of up to 2 lines.
  static const double tileHeight = 172;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / tileWidth).floor().clamp(2, 6);
        // Larger text (accessibility) needs taller cards.
        final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
        return GridView.builder(
          shrinkWrap: !scrollable,
          physics: scrollable ? null : const NeverScrollableScrollPhysics(),
          padding: padding,
          itemCount: items.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: XSizes.spaceBtwItems,
            crossAxisSpacing: XSizes.spaceBtwItems,
            mainAxisExtent: tileHeight * scale,
          ),
          itemBuilder: (context, index) => _XMenuGridTile(item: items[index]),
        );
      },
    );
  }
}

class _XMenuGridTile extends StatelessWidget {
  const _XMenuGridTile({required this.item});

  final XMenuGridItem item;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: item.title,
      child: InkWell(
        key: item.key,
        onTap: item.onTap,
        borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
        child: XRoundedContainer(
          showBorder: true,
          padding: const EdgeInsets.all(XSizes.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              /// Icon
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: item.color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(item.icon, color: item.color),
              ),
              const SizedBox(height: XSizes.sm),

              /// Title and description
              Text(item.title, style: textTheme.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: XSizes.xs),
              Expanded(
                child: Text(item.subTitle, style: textTheme.labelMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
