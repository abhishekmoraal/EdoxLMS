import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../library/controllers/library_controller.dart';
import '../../controllers/member_controller.dart';
import '../../models/member_model.dart';
import 'widgets/member_tile.dart';

/// -- Search and filter members: All, Active, Expiring soon (7 days), Expired, Unassigned (paid, no seat).
class MembersScreen extends ConsumerStatefulWidget {
  const MembersScreen({super.key, this.initialFilter = MemberFilter.all});

  final MemberFilter initialFilter;

  @override
  ConsumerState<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends ConsumerState<MembersScreen> {
  late MemberFilter _filter = widget.initialFilter;
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(currentLibraryProvider);
    final members = ref.watch(membersProvider);
    final canAdd = library?.can(StaffPermission.addMembers) ?? false;

    return Scaffold(
      appBar: const XAppBar(title: Text('Members'), showBackArrow: true),
      floatingActionButton: canAdd
          ? FloatingActionButton.extended(
              onPressed: () => context.push(XRoutes.memberNew),
              icon: const Icon(Iconsax.user_add),
              label: const Text('Add member'),
            )
          : null,
      body: Column(
        children: [
          /// Search
          Padding(
            padding: const EdgeInsets.fromLTRB(XSizes.defaultSpace, XSizes.sm, XSizes.defaultSpace, 0),
            child: TextField(
              onChanged: (value) => setState(() => _search = value),
              decoration: const InputDecoration(
                prefixIcon: Icon(Iconsax.search_normal),
                hintText: 'Search by name, mobile or seat',
              ),
            ),
          ),

          /// Filters
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: XSizes.defaultSpace, vertical: XSizes.sm),
              children: [
                for (final filter in MemberFilter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: XSizes.sm),
                    child: ChoiceChip(
                      label: Text(filter.label),
                      selected: _filter == filter,
                      onSelected: (_) => setState(() => _filter = filter),
                    ),
                  ),
              ],
            ),
          ),

          /// List
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => ref.refresh(membersProvider.future),
              child: XAsyncView<List<MemberModel>>(
                value: members,
                onRetry: () => ref.invalidate(membersProvider),
                builder: (list) {
                  final shown = list.where((m) => m.matches(_filter) && m.matchesSearch(_search)).toList();
                  if (shown.isEmpty) {
                    return ListView(
                      children: [
                        XEmptyState(
                          icon: Iconsax.people,
                          title: list.isEmpty ? 'No members yet' : 'No members found',
                          subTitle: list.isEmpty && canAdd ? 'Add your first member.' : null,
                        ),
                      ],
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(XSizes.defaultSpace, 0, XSizes.defaultSpace, 96),
                    itemCount: shown.length,
                    separatorBuilder: (_, _) => const SizedBox(height: XSizes.sm),
                    itemBuilder: (context, index) =>
                        XMemberTile(member: shown[index], onTap: () => context.push(XRoutes.member(shown[index].id))),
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
