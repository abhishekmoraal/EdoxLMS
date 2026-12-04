import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/assets/app_assets.dart';
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../attendance/controllers/attendance_controller.dart';
import '../../../library/controllers/library_controller.dart';
import '../../controllers/member_controller.dart';
import '../../models/member_model.dart';
import 'widgets/member_card.dart';

/// -- Search and filter members: Present (checked in today, the default), Active, All, Expired, Expiring soon
/// (7 days), Unassigned (paid, no seat).
class MembersScreen extends ConsumerStatefulWidget {
  const MembersScreen({super.key, this.initialFilter = MemberFilter.present});

  final MemberFilter initialFilter;

  @override
  ConsumerState<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends ConsumerState<MembersScreen> {
  late MemberFilter _filter = widget.initialFilter;
  String _search = '';

  /// Members just moved to the Bin: hidden at once, before the list reloads.
  final _removed = <String>{};

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(currentLibraryProvider);
    final members = ref.watch(membersProvider);
    final present = ref.watch(presentTodayProvider);
    final canAdd = library?.can(StaffPermission.addMembers) ?? false;
    final canDelete = library?.can(StaffPermission.deleteMembers) ?? false;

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
                hintText: 'Search by name, mobile, email or seat',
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
              onRefresh: () {
                ref.invalidate(attendanceTodayProvider);
                return ref.refresh(membersProvider.future);
              },
              child: XAsyncView<List<MemberModel>>(
                value: members,
                onRetry: () => ref.invalidate(membersProvider),
                builder: (list) {
                  final shown = list
                      .where(
                        (m) =>
                            !_removed.contains(m.id) &&
                            m.matches(_filter, present: present) &&
                            m.matchesSearch(_search),
                      )
                      .toList();
                  if (shown.isEmpty) {
                    return ListView(
                      children: [
                        XEmptyState(
                          icon: Iconsax.people,
                          animation: list.isEmpty ? XAssets.lottieEmpty : null,
                          title: list.isEmpty
                              ? 'No members yet'
                              : _filter == MemberFilter.present && _search.isEmpty
                              ? 'Nobody has checked in today'
                              : 'No members found',
                          subTitle: list.isEmpty && canAdd ? 'Add your first member.' : null,
                        ),
                      ],
                    );
                  }

                  /// Cards: two in a row on phones, more on tablets and the web
                  return LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = ((constraints.maxWidth - XSizes.defaultSpace * 2) / 250).floor().clamp(2, 6);
                      final rows = (shown.length / columns).ceil();
                      return ListView.separated(
                        padding: const EdgeInsets.fromLTRB(XSizes.defaultSpace, 0, XSizes.defaultSpace, 96),
                        itemCount: rows,
                        separatorBuilder: (_, _) => const SizedBox(height: XSizes.sm),
                        itemBuilder: (context, row) => IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var c = 0; c < columns; c++) ...[
                                if (c > 0) const SizedBox(width: XSizes.sm),
                                Expanded(
                                  child: row * columns + c < shown.length
                                      ? _card(shown[row * columns + c], canDelete)
                                      : const SizedBox.shrink(),
                                ),
                              ],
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

  Widget _card(MemberModel member, bool canDelete) => XMemberCard(
    member: member,
    onTap: () => context.push(XRoutes.member(member.id)),
    onDelete: canDelete ? () => _delete(member) : null,
  );

  /// The card disappears as soon as the owner says yes; it comes back if the server refuses.
  Future<void> _delete(MemberModel member) async {
    final deleted = await XMemberDelete.run(
      context,
      ref,
      member,
      onConfirmed: () => setState(() => _removed.add(member.id)),
    );
    if (!deleted && mounted) setState(() => _removed.remove(member.id));
  }
}
