import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../controllers/administration_controller.dart';
import '../../models/admin_models.dart';

Color adminStatusColor(AdminLibraryModel l) =>
    !l.isActive ? XColors.error : (l.isTrial ? XColors.info : XColors.success);

/// -- All libraries with owner name and mobile; tap one for its plan and actions.
class AdminLibrariesScreen extends ConsumerStatefulWidget {
  const AdminLibrariesScreen({super.key});

  @override
  ConsumerState<AdminLibrariesScreen> createState() => _AdminLibrariesScreenState();
}

class _AdminLibrariesScreenState extends ConsumerState<AdminLibrariesScreen> {
  String _search = '';
  String _status = 'All';

  @override
  Widget build(BuildContext context) {
    final libraries = ref.watch(adminLibrariesProvider);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: const XAppBar(title: Text('All libraries'), showBackArrow: true),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(XSizes.defaultSpace, XSizes.sm, XSizes.defaultSpace, 0),
            child: TextField(
              onChanged: (v) => setState(() => _search = v),
              decoration: const InputDecoration(
                prefixIcon: Icon(Iconsax.search_normal),
                hintText: 'Search library, owner, mobile, city',
              ),
            ),
          ),
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: XSizes.defaultSpace, vertical: XSizes.sm),
              children: [
                for (final status in const ['All', 'On trial', 'Paid', 'Expired'])
                  Padding(
                    padding: const EdgeInsets.only(right: XSizes.sm),
                    child: ChoiceChip(
                      label: Text(status),
                      selected: _status == status,
                      onSelected: (_) => setState(() => _status = status),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => ref.refresh(adminLibrariesProvider.future),
              child: XAsyncView<List<AdminLibraryModel>>(
                value: libraries,
                onRetry: () => ref.invalidate(adminLibrariesProvider),
                builder: (list) {
                  final shown = list
                      .where((l) => l.matchesSearch(_search) && (_status == 'All' || l.statusLabel == _status))
                      .toList();
                  if (shown.isEmpty) return const XEmptyState(icon: Iconsax.building_4, title: 'No libraries found');
                  return ListView.separated(
                    padding: const EdgeInsets.all(XSizes.defaultSpace),
                    itemCount: shown.length,
                    separatorBuilder: (_, _) => const SizedBox(height: XSizes.sm),
                    itemBuilder: (context, index) {
                      final l = shown[index];
                      return InkWell(
                        onTap: () => context.push(XRoutes.adminLibrary(l.id)),
                        borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
                        child: XRoundedContainer(
                          child: Row(
                            children: [
                              const CircleAvatar(child: Icon(Iconsax.book_1)),
                              const SizedBox(width: XSizes.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(l.name, style: textTheme.titleLarge),
                                    Text(
                                      '${l.ownerName ?? 'Owner'} · ${l.ownerPhone == null ? '' : XHelperFunctions.formatPhone(l.ownerPhone!)}',
                                      style: textTheme.labelMedium,
                                    ),
                                    Text(
                                      '${l.planName ?? (l.isTrial ? 'Trial' : 'No plan')} · until '
                                      '${XHelperFunctions.getFormattedDate(XHelperFunctions.toIndiaTime(l.accessUntil))}'
                                      ' · ${l.memberCount} members',
                                      style: textTheme.labelMedium,
                                    ),
                                  ],
                                ),
                              ),
                              XStatusChip(label: l.statusLabel, color: adminStatusColor(l)),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
