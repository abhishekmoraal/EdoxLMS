import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../utils/constants/sizes.dart';
import '../manage.dart';

class XManageMenuTile extends StatelessWidget {
  const XManageMenuTile({super.key, required this.section, this.onTap});

  final XManageSection section;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
      child: XRoundedContainer(
        child: Row(
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: section.color.withValues(alpha: 0.18),
              child: Icon(section.icon, color: section.color),
            ),
            const SizedBox(width: XSizes.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(section.title, style: textTheme.titleLarge),
                  Text(section.subTitle, style: textTheme.labelMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            const Icon(Iconsax.arrow_right_3),
          ],
        ),
      ),
    );
  }
}
