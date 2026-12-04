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
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../../utils/validators/validation.dart';
import '../../../library/controllers/library_controller.dart';
import '../../../library/models/staff_member_model.dart';

/// -- Settings > Team members (owner only): staff sign in with their email (Google or email + password) and get only
/// the chosen permissions. The mobile number is for contact. Permissions are enforced in Supabase (RLS and
/// functions); changes reach the staff member within a minute, without signing in again.
class TeamScreen extends ConsumerWidget {
  const TeamScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staff = ref.watch(staffProvider);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: const XAppBar(title: Text('Team members'), showBackArrow: true),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context, null),
        icon: const Icon(Iconsax.user_add),
        label: const Text('Add staff'),
      ),
      body: XAsyncView<List<StaffMemberModel>>(
        value: staff,
        onRetry: () => ref.invalidate(staffProvider),
        builder: (list) {
          if (list.isEmpty) {
            return const XEmptyState(
              icon: Iconsax.profile_2user,
              title: 'No team members',
              subTitle:
                  'Add staff by their email (Gmail). They sign in with Google or email and see only what you '
                  'allow.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(XSizes.defaultSpace, XSizes.defaultSpace, XSizes.defaultSpace, 96),
            itemCount: list.length,
            separatorBuilder: (_, _) => const SizedBox(height: XSizes.sm),
            itemBuilder: (context, index) {
              final s = list[index];
              return InkWell(
                key: ValueKey('staff_${s.id}'),
                onTap: () => _edit(context, s),
                borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
                child: XRoundedContainer(
                  child: Row(
                    children: [
                      const CircleAvatar(child: Icon(Iconsax.user)),
                      const SizedBox(width: XSizes.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.name, style: textTheme.titleLarge, overflow: TextOverflow.ellipsis),
                            Text(
                              s.email ?? 'Add their email so they can sign in',
                              style: textTheme.labelMedium?.copyWith(color: s.email == null ? XColors.warning : null),
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (s.mobile.isNotEmpty)
                              Text(XHelperFunctions.formatPhone(s.mobile), style: textTheme.labelMedium),
                            const SizedBox(height: XSizes.xs),
                            Wrap(
                              spacing: XSizes.xs,
                              runSpacing: XSizes.xs,
                              children: [
                                XStatusChip(
                                  label: s.permissions.isEmpty
                                      ? 'Can only view'
                                      : '${s.permissions.length} permission${s.permissions.length == 1 ? '' : 's'}',
                                  color: XColors.primary,
                                ),
                                if (s.email != null)
                                  XStatusChip(
                                    label: s.hasSignedIn ? 'Signed in' : 'Not signed in yet',
                                    color: s.hasSignedIn ? XColors.success : XColors.grey,
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove',
                        onPressed: () async {
                          final ok = await XDialogs.confirm(
                            context,
                            title: 'Remove ${s.name}?',
                            message: 'They lose access to this library at once.',
                            confirmLabel: 'Remove',
                          );
                          if (ok) {
                            await xRun(
                              () => ref.read(libraryControllerProvider).deleteStaff(s.id),
                              success: 'Team member removed',
                            );
                          }
                        },
                        icon: const Icon(Iconsax.trash, color: XColors.error),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _edit(BuildContext context, StaffMemberModel? staff) {
    return XDialogs.sheet(
      context,
      title: staff == null ? 'Add team member' : 'Edit ${staff.name}',
      child: _StaffForm(staff: staff),
    );
  }
}

class _StaffForm extends ConsumerStatefulWidget {
  const _StaffForm({this.staff});

  final StaffMemberModel? staff;

  @override
  ConsumerState<_StaffForm> createState() => _StaffFormState();
}

class _StaffFormState extends ConsumerState<_StaffForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.staff?.name);
  late final _email = TextEditingController(text: widget.staff?.email);
  late final _mobile = TextEditingController(text: widget.staff?.mobile);
  late final Set<StaffPermission> _permissions = {...?widget.staff?.permissions};

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _mobile.dispose();
    super.dispose();
  }

  /// The same email can be staff only once in a library (the database checks it too).
  String? _validateEmail(String? value) {
    final error = XValidator.validateEmail(value);
    if (error != null) return error;
    final email = value!.trim().toLowerCase();
    final others = ref.read(staffProvider).value ?? const <StaffMemberModel>[];
    final taken = others.any((s) => s.email == email && s.id != widget.staff?.id);
    return taken ? 'This email is already a team member of this library.' : null;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          /// Name
          TextFormField(
            key: const ValueKey('staff_name'),
            controller: _name,
            textCapitalization: TextCapitalization.words,
            validator: (v) => XValidator.validateEmptyText('Name', v),
            decoration: const InputDecoration(prefixIcon: Icon(Iconsax.user), labelText: 'Name'),
          ),
          const SizedBox(height: XSizes.spaceBtwInputFields),

          /// Email (login)
          TextFormField(
            key: const ValueKey('staff_email'),
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            validator: _validateEmail,
            decoration: const InputDecoration(
              prefixIcon: Icon(Iconsax.direct_right),
              labelText: 'Email / Gmail (used to sign in)',
            ),
          ),
          const SizedBox(height: XSizes.spaceBtwInputFields),

          /// Mobile (contact only)
          TextFormField(
            key: const ValueKey('staff_mobile'),
            controller: _mobile,
            keyboardType: TextInputType.phone,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
            validator: XValidator.validatePhoneNumber,
            decoration: const InputDecoration(
              prefixIcon: Icon(Iconsax.mobile),
              prefixText: '+91 ',
              labelText: 'Mobile number (contact)',
            ),
          ),
          const SizedBox(height: XSizes.sm),
          Text(
            'They sign in with this email, using Google or an email and password, and see only what you allow.',
            style: textTheme.labelMedium,
          ),
          const SizedBox(height: XSizes.spaceBtwItems),

          /// Permissions
          Text('Permissions', style: textTheme.titleMedium),
          for (final permission in StaffPermission.values)
            CheckboxListTile(
              key: ValueKey('perm_${permission.value}'),
              contentPadding: EdgeInsets.zero,
              value: _permissions.contains(permission),
              title: Text(permission.label),
              onChanged: (value) =>
                  setState(() => value == true ? _permissions.add(permission) : _permissions.remove(permission)),
            ),
          const SizedBox(height: XSizes.spaceBtwItems),
          XAsyncButton(
            key: const ValueKey('staff_save'),
            label: 'Save',
            errorTitle: 'Could not save',
            onPressed: () async {
              if (!_formKey.currentState!.validate()) return;
              await ref
                  .read(libraryControllerProvider)
                  .saveStaff(
                    id: widget.staff?.id,
                    name: _name.text,
                    email: _email.text,
                    mobile: _mobile.text,
                    permissions: _permissions,
                  );
              XLoaders.successSnackBar(title: 'Team member saved');
              if (context.mounted) Navigator.pop(context);
            },
          ),
        ],
      ),
    );
  }
}
