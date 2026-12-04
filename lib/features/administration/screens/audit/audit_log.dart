import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../controllers/administration_controller.dart';
import '../../models/admin_control_models.dart';

/// -- Every action done in the Administration app, newest first. Tap a row to open its library.
class AdminAuditLogScreen extends ConsumerStatefulWidget {
  const AdminAuditLogScreen({super.key});

  @override
  ConsumerState<AdminAuditLogScreen> createState() => _AdminAuditLogScreenState();
}

class _AdminAuditLogScreenState extends ConsumerState<AdminAuditLogScreen> {
  String _search = '';
  AuditCategory _category = AuditCategory.all;

  @override
  Widget build(BuildContext context) {
    final log = ref.watch(adminAuditLogProvider(null));

    return Scaffold(
      appBar: const XAppBar(title: Text('Activity log'), showBackArrow: true),
      body: Column(
        children: [
          /// Search and filter
          Padding(
            padding: const EdgeInsets.fromLTRB(XSizes.defaultSpace, XSizes.sm, XSizes.defaultSpace, 0),
            child: TextField(
              onChanged: (v) => setState(() => _search = v),
              decoration: const InputDecoration(
                prefixIcon: Icon(Iconsax.search_normal),
                hintText: 'Search action, library, admin',
              ),
            ),
          ),
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: XSizes.defaultSpace, vertical: XSizes.sm),
              children: [
                for (final category in AuditCategory.values)
                  Padding(
                    padding: const EdgeInsets.only(right: XSizes.sm),
                    child: ChoiceChip(
                      label: Text(category.label),
                      selected: _category == category,
                      onSelected: (_) => setState(() => _category = category),
                    ),
                  ),
              ],
            ),
          ),

          /// Entries
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => ref.refresh(adminAuditLogProvider(null).future),
              child: XAsyncView<List<AdminAuditEntry>>(
                value: log,
                onRetry: () => ref.invalidate(adminAuditLogProvider(null)),
                builder: (list) {
                  final shown = list
                      .where(
                        (e) => (_category == AuditCategory.all || e.category == _category) && e.matchesSearch(_search),
                      )
                      .toList();
                  if (shown.isEmpty) return const XEmptyState(icon: Iconsax.document_text, title: 'No actions yet');
                  return ListView.separated(
                    padding: const EdgeInsets.all(XSizes.defaultSpace),
                    itemCount: shown.length,
                    separatorBuilder: (_, _) => const SizedBox(height: XSizes.sm),
                    itemBuilder: (context, index) => XAuditTile(entry: shown[index]),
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

/// -- One admin action: what, which library, who and when.
class XAuditTile extends StatelessWidget {
  const XAuditTile({super.key, required this.entry, this.showLibrary = true});

  final AdminAuditEntry entry;

  /// False on the library's own page.
  final bool showLibrary;

  static IconData iconOf(AuditCategory category) => switch (category) {
    AuditCategory.libraries => Iconsax.building_4,
    AuditCategory.subscriptions => Iconsax.calendar_add,
    AuditCategory.messages => Iconsax.message_text,
    AuditCategory.plans => Iconsax.crown_1,
    AuditCategory.team => Iconsax.profile_2user,
    AuditCategory.settings => Iconsax.setting_2,
    AuditCategory.all => Iconsax.document_text,
  };

  static Color colorOf(String action) => switch (action) {
    'library_suspended' || 'plan_deleted' || 'admin_removed' => XColors.error,
    'library_reactivated' || 'subscription_extended' || 'admin_added' => XColors.success,
    'owners_messaged' || 'announcement_sent' => XColors.info,
    _ => XColors.primary,
  };

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final e = entry;
    final color = colorOf(e.action);
    final opensLibrary = showLibrary && e.libraryId != null;

    return InkWell(
      onTap: opensLibrary ? () => context.push(XRoutes.adminLibrary(e.libraryId!)) : null,
      borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
      child: XRoundedContainer(
        padding: const EdgeInsets.all(XSizes.sm + 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: color.withValues(alpha: 0.15),
              child: Icon(iconOf(e.category), color: color, size: 18),
            ),
            const SizedBox(width: XSizes.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.title, style: textTheme.titleMedium),
                  if (showLibrary && e.libraryName != null) Text(e.libraryName!, style: textTheme.titleSmall),
                  if (e.summary.isNotEmpty) Text(e.summary, style: textTheme.bodyMedium),
                  for (final change in e.changes.take(6))
                    Text(change, style: textTheme.labelSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                  Text(
                    '${e.adminName ?? 'Admin'} · ${XHelperFunctions.formatDateTime(e.createdAt)}',
                    style: textTheme.labelMedium,
                  ),
                ],
              ),
            ),
            if (opensLibrary) const Icon(Iconsax.arrow_right_3, size: 16, color: XColors.darkGrey),
          ],
        ),
      ),
    );
  }
}
