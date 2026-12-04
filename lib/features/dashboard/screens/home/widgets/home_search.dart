import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../routes/routes.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../../members/screens/member_details/widgets/member_sheets.dart';

/// -- "Search members by name, mobile or seat": opens the member search; picking one opens the member.
class XHomeSearch extends StatelessWidget {
  const XHomeSearch({super.key});

  Future<void> _search(BuildContext context) async {
    final router = GoRouter.of(context);
    final member = await XMemberSheets.pick(context, title: 'Find a member');
    if (member != null) router.push(XRoutes.member(member.id));
  }

  @override
  Widget build(BuildContext context) {
    final dark = XHelperFunctions.isDarkMode(context);
    return InkWell(
      key: const ValueKey('home_search'),
      onTap: () => _search(context),
      borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
      child: XRoundedContainer(
        showBorder: true,
        borderColor: dark ? XColors.borderDark : XColors.borderLight,
        padding: const EdgeInsets.symmetric(horizontal: XSizes.md, vertical: XSizes.sm + 4),
        child: Row(
          children: [
            const Icon(Iconsax.search_normal, color: XColors.darkGrey),
            const SizedBox(width: XSizes.sm),
            Expanded(
              child: Text(
                'Search members by name, mobile or seat',
                style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: XColors.darkGrey),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
