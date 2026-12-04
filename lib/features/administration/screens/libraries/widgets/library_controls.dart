import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/buttons/async_button.dart';
import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../common/widgets/popups/dialogs.dart';
import '../../../../../data/repositories/administration/administration_repository.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/helpers/launcher_helper.dart';
import '../../../../../utils/popups/loaders.dart';
import '../../../../../utils/validators/validation.dart';
import '../../../../../utils/constants/enums.dart';
import '../../../../subscription/controllers/subscription_controller.dart';
import '../../../../subscription/models/plan_models.dart';
import '../../../../subscription/models/subscription_models.dart';
import '../../../controllers/administration_controller.dart';
import '../../../models/admin_models.dart';

/// -- Administration controls for one library. Every action is checked and logged in the database.
class XLibraryControls {
  XLibraryControls._();

  static const suspendReasons = ['Payment pending', 'Owner asked to pause', 'Policy violation', 'Duplicate library'];

  static Future<void> suspend(BuildContext context, AdminLibraryModel library) => XDialogs.sheet(
    context,
    title: 'Suspend ${library.name}',
    child: _SuspendForm(library: library),
  );

  /// Asks first, then gives access back (the end date stays as it was).
  static Future<void> reactivate(BuildContext context, WidgetRef ref, AdminLibraryModel library) async {
    final ok = await XDialogs.confirm(
      context,
      title: 'Reactivate ${library.name}?',
      message: 'The owner and staff can use the library again until its end date.',
      confirmLabel: 'Reactivate',
      destructive: false,
    );
    if (!ok) return;
    await ref.read(administrationRepositoryProvider).reactivateLibrary(library.id);
    refreshAdminData(ref);
    XLoaders.successSnackBar(title: 'Library reactivated');
  }

  static Future<void> changePlan(BuildContext context, AdminLibraryModel library) => XDialogs.sheet(
    context,
    title: 'Plan and seats',
    child: _PlanForm(library: library),
  );

  static Future<void> addExtraSeats(BuildContext context, AdminLibraryModel library) => XDialogs.sheet(
    context,
    title: 'Add extra seats (free)',
    child: _AddSeatsForm(library: library),
  );

  static Future<void> recordOfflinePayment(BuildContext context, AdminLibraryModel library) => XDialogs.sheet(
    context,
    title: 'Record an offline payment',
    child: _OfflinePaymentForm(library: library),
  );

  static Future<void> edit(BuildContext context, AdminLibraryModel library) => XDialogs.sheet(
    context,
    title: 'Edit library',
    child: _EditForm(library: library),
  );

  static Future<void> message(BuildContext context, AdminLibraryModel library) => XDialogs.sheet(
    context,
    title: 'Message ${library.ownerName ?? 'owner'}',
    child: XOwnerMessageForm(
      libraryIds: [library.id],
      whatsAppPhone: library.ownerPhone,
      sendLabel: 'Send in-app message',
      popOnSent: true,
    ),
  );
}

/* ---------------------------- Suspend ---------------------------------*/

class _SuspendForm extends ConsumerStatefulWidget {
  const _SuspendForm({required this.library});

  final AdminLibraryModel library;

  @override
  ConsumerState<_SuspendForm> createState() => _SuspendFormState();
}

class _SuspendFormState extends ConsumerState<_SuspendForm> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        XRoundedContainer(
          backgroundColor: XColors.warning.withValues(alpha: 0.12),
          child: Text(
            'The owner and staff can open the library but cannot change anything. They see the reason below. '
            'Nothing is deleted, and you can reactivate it any time.',
            style: textTheme.labelMedium,
          ),
        ),
        const SizedBox(height: XSizes.spaceBtwItems),

        /// Quick reasons
        Wrap(
          spacing: XSizes.sm,
          runSpacing: XSizes.sm,
          children: [
            for (final reason in XLibraryControls.suspendReasons)
              ActionChip(label: Text(reason), onPressed: () => setState(() => _reason.text = reason)),
          ],
        ),
        const SizedBox(height: XSizes.spaceBtwItems),
        TextField(
          controller: _reason,
          maxLines: 2,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            prefixIcon: Icon(Iconsax.info_circle),
            labelText: 'Reason (shown to the owner)',
          ),
        ),
        const SizedBox(height: XSizes.spaceBtwSections),
        XAsyncButton(
          label: 'Suspend library',
          icon: Iconsax.lock,
          errorTitle: 'Could not suspend',
          onPressed: _reason.text.trim().length < 3
              ? null
              : () async {
                  final navigator = Navigator.of(context);
                  final ok = await XDialogs.confirm(
                    context,
                    title: 'Suspend ${widget.library.name}?',
                    message: 'Reason: ${_reason.text.trim()}',
                    confirmLabel: 'Suspend',
                  );
                  if (!ok) return;
                  await ref.read(administrationRepositoryProvider).suspendLibrary(widget.library.id, _reason.text);
                  refreshAdminData(ref);
                  XLoaders.successSnackBar(title: 'Library suspended');
                  if (navigator.mounted) navigator.pop();
                },
        ),
      ],
    );
  }
}

/* ---------------------------- Plan and extra seats ---------------------------------*/

class _PlanForm extends ConsumerStatefulWidget {
  const _PlanForm({required this.library});

  final AdminLibraryModel library;

  @override
  ConsumerState<_PlanForm> createState() => _PlanFormState();
}

class _PlanFormState extends ConsumerState<_PlanForm> {
  final _formKey = GlobalKey<FormState>();
  late String? _planId = widget.library.planId;
  late final _extraSeats = TextEditingController(text: '${widget.library.extraSeats}');

  @override
  void dispose() {
    _extraSeats.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final l = widget.library;
    final plans = ref.watch(adminPlansProvider).value ?? const <SubscriptionPlanModel>[];
    final plan = plans.where((p) => p.id == _planId).firstOrNull;
    final included = plan?.includedSeats ?? l.includedSeats ?? 0;
    final extra = int.tryParse(_extraSeats.text) ?? 0;
    final limit = included + extra;

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Now: ${l.isTrial ? 'Free Trial (no seat limit)' : '${l.planName ?? 'No plan'} · ${l.includedSeats ?? 0} included'
                      ' + ${l.extraSeats} extra = ${l.seatLimit} seats'} · ${l.seatCount} in use',
            style: textTheme.labelMedium,
          ),
          const SizedBox(height: XSizes.spaceBtwItems),

          /// Plan
          DropdownButtonFormField<String?>(
            initialValue: plans.any((p) => p.id == _planId) ? _planId : null,
            isExpanded: true,
            decoration: const InputDecoration(prefixIcon: Icon(Iconsax.crown_1), labelText: 'Plan'),
            items: [
              DropdownMenuItem<String?>(value: null, child: Text(l.isTrial ? 'Keep Free Trial' : 'Keep current plan')),
              for (final p in plans.where((p) => p.isActive || p.id == l.planId))
                DropdownMenuItem<String?>(
                  value: p.id,
                  child: Text('${p.name} (${p.includedSeats} seats)', overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (id) => setState(() => _planId = id),
          ),
          if (l.isTrial && _planId != null)
            Padding(
              padding: const EdgeInsets.only(top: XSizes.xs),
              child: Text(
                'Choosing a plan ends the free trial. The end date does not change.',
                style: textTheme.labelSmall,
              ),
            ),
          const SizedBox(height: XSizes.spaceBtwInputFields),

          /// Extra seats
          TextFormField(
            controller: _extraSeats,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
            validator: (v) => XValidator.validateInt('Extra seats', v, 0, 10000),
            decoration: const InputDecoration(prefixIcon: Icon(Iconsax.add_square), labelText: 'Extra seats'),
          ),
          if (!l.isTrial || _planId != null)
            Padding(
              padding: const EdgeInsets.only(top: XSizes.xs),
              child: Text(
                'Seat limit: $included included + $extra extra = $limit seats (until the plan end date).',
                style: textTheme.labelSmall,
              ),
            ),
          if ((!l.isTrial || _planId != null) && limit < l.seatCount)
            Padding(
              padding: const EdgeInsets.only(top: XSizes.xs),
              child: Text(
                'The library already has ${l.seatCount} seats. They stay; no new seats can be added.',
                style: textTheme.labelSmall!.copyWith(color: XColors.warning),
              ),
            ),
          const SizedBox(height: XSizes.spaceBtwSections),
          XAsyncButton(
            label: 'Save',
            icon: Iconsax.tick_circle,
            onPressed: () async {
              if (!_formKey.currentState!.validate()) return;
              final navigator = Navigator.of(context);
              await ref
                  .read(administrationRepositoryProvider)
                  .setLibraryPlan(l.id, planId: _planId, extraSeats: int.parse(_extraSeats.text));
              refreshAdminData(ref);
              XLoaders.successSnackBar(title: 'Plan and seats saved');
              if (navigator.mounted) navigator.pop();
            },
          ),
        ],
      ),
    );
  }
}

/* ---------------------------- Extra seats without payment ---------------------------------*/

class _AddSeatsForm extends ConsumerStatefulWidget {
  const _AddSeatsForm({required this.library});

  final AdminLibraryModel library;

  @override
  ConsumerState<_AddSeatsForm> createState() => _AddSeatsFormState();
}

class _AddSeatsFormState extends ConsumerState<_AddSeatsForm> {
  final _formKey = GlobalKey<FormState>();
  final _seats = TextEditingController(text: '1');
  final _note = TextEditingController();

  @override
  void dispose() {
    _seats.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.library;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Free extra seats until the plan end date (${istDate(l.accessUntil)}). Now ${l.extraSeats} extra.',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: XSizes.spaceBtwItems),
          TextFormField(
            controller: _seats,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            validator: (v) => XValidator.validateInt('Seats', v, 1, 1000),
            decoration: const InputDecoration(prefixIcon: Icon(Iconsax.add_square), labelText: 'Seats to add'),
          ),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          TextField(
            controller: _note,
            decoration: const InputDecoration(prefixIcon: Icon(Iconsax.note), labelText: 'Reason / note (optional)'),
          ),
          const SizedBox(height: XSizes.spaceBtwSections),
          XAsyncButton(
            label: 'Add seats',
            icon: Iconsax.tick_circle,
            onPressed: () async {
              if (!_formKey.currentState!.validate()) return;
              final navigator = Navigator.of(context);
              await ref.read(administrationRepositoryProvider).addExtraSeats(l.id, int.parse(_seats.text), _note.text);
              refreshAdminData(ref);
              ref.invalidate(subscriptionOrdersProvider(l.id));
              XLoaders.successSnackBar(title: 'Extra seats added');
              if (navigator.mounted) navigator.pop();
            },
          ),
        ],
      ),
    );
  }
}

/* ---------------------------- Offline payment ---------------------------------*/

class _OfflinePaymentForm extends ConsumerStatefulWidget {
  const _OfflinePaymentForm({required this.library});

  final AdminLibraryModel library;

  @override
  ConsumerState<_OfflinePaymentForm> createState() => _OfflinePaymentFormState();
}

class _OfflinePaymentFormState extends ConsumerState<_OfflinePaymentForm> {
  final _formKey = GlobalKey<FormState>();
  late PaymentType _type = widget.library.isTrial ? PaymentType.newPlan : PaymentType.renewal;
  late String? _planId = widget.library.planId;
  int _months = 1;
  final _seats = TextEditingController(text: '1');
  final _amount = TextEditingController();
  final _note = TextEditingController();

  @override
  void dispose() {
    for (final c in [_seats, _amount, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  static const _types = [
    PaymentType.newPlan,
    PaymentType.renewal,
    PaymentType.extraSeats,
    PaymentType.upgradeNextCycle,
    PaymentType.upgradeNow,
  ];

  @override
  Widget build(BuildContext context) {
    final l = widget.library;
    final plans = ref.watch(adminPlansProvider).value ?? const <SubscriptionPlanModel>[];
    final extra = _type == PaymentType.extraSeats;

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'For a payment received outside Razorpay (cash, bank transfer). It is applied like an online payment.',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: XSizes.spaceBtwItems),
          DropdownButtonFormField<PaymentType>(
            initialValue: _type,
            isExpanded: true,
            decoration: const InputDecoration(prefixIcon: Icon(Iconsax.receipt_2), labelText: 'Payment for'),
            items: [for (final t in _types) DropdownMenuItem(value: t, child: Text(t.label))],
            onChanged: (t) => setState(() => _type = t!),
          ),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          if (extra)
            TextFormField(
              controller: _seats,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              validator: (v) => XValidator.validateInt('Seats', v, 1, 1000),
              decoration: const InputDecoration(prefixIcon: Icon(Iconsax.add_square), labelText: 'Extra seats'),
            )
          else ...[
            DropdownButtonFormField<String?>(
              initialValue: plans.any((p) => p.id == _planId) ? _planId : null,
              isExpanded: true,
              validator: (v) => v == null ? 'Choose a plan' : null,
              decoration: const InputDecoration(prefixIcon: Icon(Iconsax.crown_1), labelText: 'Plan'),
              items: [
                for (final p in plans.where((p) => p.isActive))
                  DropdownMenuItem<String?>(
                    value: p.id,
                    child: Text(p.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (id) => setState(() => _planId = id),
            ),
            const SizedBox(height: XSizes.spaceBtwInputFields),
            Wrap(
              spacing: XSizes.sm,
              children: [
                for (final m in planDurations)
                  ChoiceChip(
                    label: Text(durationLabel(m)),
                    selected: _months == m,
                    onSelected: (_) => setState(() => _months = m),
                  ),
              ],
            ),
          ],
          const SizedBox(height: XSizes.spaceBtwInputFields),
          TextFormField(
            controller: _amount,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            decoration: const InputDecoration(
              prefixText: '₹ ',
              prefixIcon: Icon(Iconsax.money),
              labelText: 'Amount received',
              helperText: 'Empty: the app price.',
            ),
          ),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          TextField(
            controller: _note,
            decoration: const InputDecoration(
              prefixIcon: Icon(Iconsax.note),
              labelText: 'Note (receipt no., UPI ref ...)',
            ),
          ),
          const SizedBox(height: XSizes.spaceBtwSections),
          XAsyncButton(
            label: 'Mark as paid',
            icon: Iconsax.tick_circle,
            errorTitle: 'Could not record the payment',
            onPressed: () async {
              if (!_formKey.currentState!.validate()) return;
              final navigator = Navigator.of(context);
              final ok = await XDialogs.confirm(
                context,
                title: 'Mark as paid?',
                message: 'The plan or seats are applied at once, as for an online payment.',
                confirmLabel: 'Mark as paid',
                destructive: false,
              );
              if (!ok) return;
              await ref
                  .read(administrationRepositoryProvider)
                  .recordOfflinePayment(
                    l.id,
                    PaymentIntent(
                      type: _type,
                      planId: extra ? null : _planId,
                      months: extra ? null : _months,
                      seats: extra ? int.parse(_seats.text) : null,
                    ),
                    amount: double.tryParse(_amount.text.trim()),
                    note: _note.text,
                  );
              refreshAdminData(ref);
              ref.invalidate(subscriptionOrdersProvider(l.id));
              ref.invalidate(subscriptionHistoryProvider(l.id));
              XLoaders.successSnackBar(title: 'Payment recorded');
              if (navigator.mounted) navigator.pop();
            },
          ),
        ],
      ),
    );
  }
}

/* ---------------------------- Edit details and note ---------------------------------*/

class _EditForm extends ConsumerStatefulWidget {
  const _EditForm({required this.library});

  final AdminLibraryModel library;

  @override
  ConsumerState<_EditForm> createState() => _EditFormState();
}

class _EditFormState extends ConsumerState<_EditForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.library.name);
  late final _address = TextEditingController(text: widget.library.address);
  late final _note = TextEditingController(text: widget.library.adminNote);

  @override
  void dispose() {
    for (final c in [_name, _address, _note]) {
      c.dispose();
    }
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
            validator: (v) => XValidator.validateMinLength('Library name', v, 2),
            decoration: const InputDecoration(prefixIcon: Icon(Iconsax.building_4), labelText: 'Library name'),
          ),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          TextFormField(
            controller: _address,
            maxLines: 2,
            decoration: const InputDecoration(prefixIcon: Icon(Iconsax.location), labelText: 'Address'),
          ),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          TextFormField(
            controller: _note,
            maxLines: 3,
            decoration: const InputDecoration(
              prefixIcon: Icon(Iconsax.note),
              labelText: 'Admin note (only admins see it)',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: XSizes.spaceBtwSections),
          XAsyncButton(
            label: 'Save',
            icon: Iconsax.tick_circle,
            onPressed: () async {
              if (!_formKey.currentState!.validate()) return;
              final navigator = Navigator.of(context);
              await ref
                  .read(administrationRepositoryProvider)
                  .updateLibrary(widget.library.id, name: _name.text, address: _address.text, note: _note.text);
              refreshAdminData(ref);
              XLoaders.successSnackBar(title: 'Library saved');
              if (navigator.mounted) navigator.pop();
            },
          ),
        ],
      ),
    );
  }
}

/* ---------------------------- Message ---------------------------------*/

/// -- Title and message sent as an in-app notification to the owners of [libraryIds]; with [whatsAppPhone], the
/// same text can also be opened in WhatsApp.
class XOwnerMessageForm extends ConsumerStatefulWidget {
  const XOwnerMessageForm({
    super.key,
    required this.libraryIds,
    this.whatsAppPhone,
    this.sendLabel = 'Send',
    this.popOnSent = false,
    this.onSent,
  });

  final List<String> libraryIds;
  final String? whatsAppPhone, sendLabel;
  final bool popOnSent;
  final VoidCallback? onSent;

  @override
  ConsumerState<XOwnerMessageForm> createState() => _XOwnerMessageFormState();
}

class _XOwnerMessageFormState extends ConsumerState<XOwnerMessageForm> {
  final _title = TextEditingController();
  final _body = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  bool get _ready => _title.text.trim().isNotEmpty && _body.text.trim().isNotEmpty && widget.libraryIds.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final count = widget.libraryIds.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _title,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Title', hintText: 'Your plan ends soon'),
        ),
        const SizedBox(height: XSizes.spaceBtwInputFields),
        TextField(
          controller: _body,
          maxLines: 5,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Message', alignLabelWithHint: true),
        ),
        const SizedBox(height: XSizes.spaceBtwSections),
        XAsyncButton(
          label: widget.sendLabel ?? 'Send',
          icon: Iconsax.send_2,
          errorTitle: 'Could not send',
          onPressed: !_ready
              ? null
              : () async {
                  final navigator = Navigator.of(context);
                  if (count > 1) {
                    final ok = await XDialogs.confirm(
                      context,
                      title: 'Send to $count libraries?',
                      message: 'Each owner gets this as an in-app notification.',
                      confirmLabel: 'Send',
                      destructive: false,
                    );
                    if (!ok) return;
                  }
                  final sent = await ref
                      .read(administrationRepositoryProvider)
                      .messageOwners(widget.libraryIds, _title.text, _body.text);
                  ref.invalidate(adminAuditLogProvider);
                  XLoaders.successSnackBar(title: 'Sent to $sent owner${sent == 1 ? '' : 's'}');
                  widget.onSent?.call();
                  if (widget.popOnSent && navigator.mounted) navigator.pop();
                },
        ),
        if (widget.whatsAppPhone != null) ...[
          const SizedBox(height: XSizes.sm),
          OutlinedButton.icon(
            onPressed: _body.text.trim().isEmpty
                ? null
                : () => XLauncher.whatsApp(
                    widget.whatsAppPhone!,
                    [_title.text.trim(), _body.text.trim()].where((t) => t.isNotEmpty).join('\n\n'),
                  ),
            icon: const Icon(Iconsax.message),
            label: const Text('Send on WhatsApp'),
          ),
        ],
      ],
    );
  }
}
