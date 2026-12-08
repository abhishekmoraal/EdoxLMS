import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../data/repositories/administration/administration_repository.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../../utils/validators/validation.dart';
import '../../controllers/administration_controller.dart';
import '../../../authentication/controllers/auth_controller.dart';
import '../../../authentication/models/user_roles.dart';
import '../../models/admin_control_models.dart';

/// -- Mobile numbers that can sign in to the Administration app. Add one, or remove one (not yourself, and
/// never the last admin; the database checks both).
class AdminTeamScreen extends ConsumerWidget {
  const AdminTeamScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final team = ref.watch(adminTeamProvider);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: const XAppBar(title: Text('Admin team'), showBackArrow: true),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => XDialogs.sheet(context, title: 'Add admin', child: const _AddAdminForm()),
        icon: const Icon(Iconsax.user_add),
        label: const Text('Add admin'),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(adminTeamProvider.future),
        child: XAsyncView<List<AdminTeamMember>>(
          value: team,
          onRetry: () => ref.invalidate(adminTeamProvider),
          builder: (list) => ListView(
            padding: const EdgeInsets.fromLTRB(XSizes.defaultSpace, XSizes.defaultSpace, XSizes.defaultSpace, 96),
            children: [
              Text(
                'Admins have full control of every library. Add only people you trust.',
                style: textTheme.labelMedium,
              ),
              const SizedBox(height: XSizes.spaceBtwItems),
              for (final admin in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: XSizes.sm),
                  child: XRoundedContainer(
                    child: Row(
                      children: [
                        const CircleAvatar(child: Icon(Iconsax.user_octagon)),
                        const SizedBox(width: XSizes.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                admin.name?.isNotEmpty == true ? admin.name! : 'Admin',
                                style: textTheme.titleLarge,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(admin.login, style: textTheme.labelMedium, overflow: TextOverflow.ellipsis),
                              Text(
                                'Added ${XHelperFunctions.getFormattedDate(XHelperFunctions.toIndiaTime(admin.createdAt))}',
                                style: textTheme.labelSmall,
                              ),
                              const SizedBox(height: XSizes.xs),
                              XPermissionChips(
                                key: ValueKey('permissions_${admin.id}'),
                                permissions: admin.permissions,
                                onChanged: (p) => xRun(() async {
                                  await ref.read(administrationRepositoryProvider).setAdminPermissions(admin.id, p);
                                  ref.invalidate(adminTeamProvider);
                                  ref.invalidate(myRolesProvider);
                                  ref.invalidate(adminAuditLogProvider);
                                }, errorTitle: 'Could not change permissions'),
                              ),
                            ],
                          ),
                        ),
                        if (admin.isMe)
                          const XStatusChip(label: 'You', color: XColors.primary)
                        else if (list.length > 1)
                          IconButton(
                            tooltip: 'Remove',
                            onPressed: () => xRun(() => _remove(context, ref, admin), errorTitle: 'Could not remove'),
                            icon: const Icon(Iconsax.trash, color: XColors.error),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, AdminTeamMember admin) async {
    final ok = await XDialogs.confirm(
      context,
      title: 'Remove ${admin.name ?? 'this admin'}?',
      message: '${admin.login} will no longer be able to open the Administration app.',
      confirmLabel: 'Remove',
    );
    if (!ok) return;
    await ref.read(administrationRepositoryProvider).removeAdmin(admin.id);
    ref.invalidate(adminTeamProvider);
    ref.invalidate(adminAuditLogProvider);
    XLoaders.successSnackBar(title: 'Admin removed');
  }
}

class _AddAdminForm extends ConsumerStatefulWidget {
  const _AddAdminForm();

  @override
  ConsumerState<_AddAdminForm> createState() => _AddAdminFormState();
}

class _AddAdminFormState extends ConsumerState<_AddAdminForm> {
  final _formKey = GlobalKey<FormState>();
  final _mobile = TextEditingController();
  final _name = TextEditingController();
  AdminPermissions _permissions = const AdminPermissions(libraries: true, payments: true, announcements: true);

  @override
  void dispose() {
    _mobile.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _name,
            validator: (v) => XValidator.validateMinLength('Name', v, 2),
            decoration: const InputDecoration(prefixIcon: Icon(Iconsax.user), labelText: 'Name'),
          ),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          TextFormField(
            key: const ValueKey('admin_mobile'),
            controller: _mobile,
            keyboardType: TextInputType.phone,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
            validator: XValidator.validatePhoneNumber,
            decoration: const InputDecoration(
              prefixIcon: Icon(Iconsax.mobile),
              prefixText: '+91 ',
              labelText: 'Mobile number',
            ),
          ),
          const SizedBox(height: XSizes.sm),
          Text(
            'They sign in to the Administration app with this mobile number and their own password.',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: XSizes.spaceBtwSections),
          Text('Permissions', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: XSizes.xs),
          XPermissionChips(permissions: _permissions, onChanged: (p) => setState(() => _permissions = p)),
          const SizedBox(height: XSizes.spaceBtwSections),
          XAsyncButton(
            label: 'Add admin',
            icon: Iconsax.user_add,
            errorTitle: 'Could not add',
            onPressed: () async {
              if (!_formKey.currentState!.validate()) return;
              final navigator = Navigator.of(context);
              final given = AdminPermissions.labels.entries.where((e) => _permissions[e.key]).map((e) => e.value);
              final ok = await XDialogs.confirm(
                context,
                title: 'Add to Administration?',
                message:
                    '${_name.text.trim()} (+91 ${_mobile.text.trim()}) can sign in to Administration with: '
                    '${given.isEmpty ? 'view only' : given.join(', ')}.',
                confirmLabel: 'Add',
                destructive: false,
              );
              if (!ok) return;
              await ref
                  .read(administrationRepositoryProvider)
                  .addAdmin(_mobile.text, _name.text.trim(), permissions: _permissions);
              ref.invalidate(adminTeamProvider);
              ref.invalidate(adminAuditLogProvider);
              XLoaders.successSnackBar(title: 'Admin added');
              if (navigator.mounted) navigator.pop();
            },
          ),
        ],
      ),
    );
  }
}

/// -- What a team member may change: plans, libraries, payments, settings, announcements, team. Reading is open to
/// every admin; the database checks each permission.
class XPermissionChips extends StatelessWidget {
  const XPermissionChips({super.key, required this.permissions, required this.onChanged});

  final AdminPermissions permissions;
  final ValueChanged<AdminPermissions> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: XSizes.xs,
      runSpacing: XSizes.xs,
      children: [
        for (final e in AdminPermissions.labels.entries)
          FilterChip(
            key: ValueKey('permission_${e.key}'),
            label: Text(e.value),
            selected: permissions[e.key],
            visualDensity: VisualDensity.compact,
            onSelected: (v) => onChanged(permissions.copyWith(e.key, v)),
          ),
      ],
    );
  }
}
