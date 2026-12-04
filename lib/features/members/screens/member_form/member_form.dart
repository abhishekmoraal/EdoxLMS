import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../data/repositories/members/member_repository.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../../utils/validators/validation.dart';
import '../../../library/controllers/library_controller.dart';
import '../../../seats/controllers/seat_controller.dart';
import '../../../seats/models/seat_models.dart';
import '../../../seats/screens/widgets/shift_chips.dart';
import '../../../seats/screens/widgets/shift_seat_picker.dart';
import '../../controllers/invoice_controller.dart';
import '../../controllers/member_controller.dart';
import '../../models/member_model.dart';
import '../invoices/widgets/invoice_sheets.dart';
import '../widgets/plan_fields.dart';

/// -- Add Member (with first payment) or Edit Member (personal details, locker, notes).
/// Field order follows the spec; name, mobile, email and gender are required. The email is the member's ID in the EDOX
/// student app, so it is unique in the library.
class MemberFormScreen extends ConsumerWidget {
  const MemberFormScreen({super.key, this.memberId});

  final String? memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (memberId == null) return const _MemberForm();
    final member = ref.watch(memberProvider(memberId!));
    return XAsyncView<MemberModel>(
      value: member,
      onRetry: () => ref.invalidate(memberProvider(memberId!)),
      builder: (data) => _MemberForm(member: data),
    );
  }
}

class _MemberForm extends ConsumerStatefulWidget {
  const _MemberForm({this.member});

  final MemberModel? member;

  @override
  ConsumerState<_MemberForm> createState() => _MemberFormState();
}

class _MemberFormState extends ConsumerState<_MemberForm> {
  final _formKey = GlobalKey<FormState>();
  late final _fullName = TextEditingController(text: widget.member?.fullName);
  late final _mobile = TextEditingController(text: widget.member?.mobile);
  late final _altMobile = TextEditingController(text: widget.member?.altMobile);
  late final _email = TextEditingController(text: widget.member?.email);
  late final _address = TextEditingController(text: widget.member?.address);
  late final _aadhaar = TextEditingController(text: widget.member?.aadhaar);
  late final _notes = TextEditingController(text: widget.member?.notes);
  late Gender? _gender = widget.member?.gender;
  late String? _lockerId = widget.member?.lockerId;
  Set<String> _shiftIds = {};
  Map<String, String?> _seatByShift = {};
  final _plan = PlanDraft(defaultStart: XHelperFunctions.todayInIndia());

  bool get _isEditing => widget.member != null;

  @override
  void dispose() {
    for (final controller in [_fullName, _mobile, _altMobile, _email, _address, _aadhaar, _notes]) {
      controller.dispose();
    }
    super.dispose();
  }

  MemberInput get _input => MemberInput(
    fullName: _fullName.text,
    mobile: _mobile.text,
    gender: _gender!,
    altMobile: _altMobile.text,
    email: _email.text,
    address: _address.text,
    aadhaar: _aadhaar.text,
    notes: _notes.text,
    lockerId: _lockerId,
  );

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_gender == null) throw 'Choose a gender.';
    final controller = ref.read(memberControllerProvider);
    if (_isEditing) {
      await controller.updateMember(widget.member!.id, _input);
      XLoaders.successSnackBar(title: 'Member updated');
      if (mounted) context.pop();
      return;
    }
    if (_shiftIds.isEmpty) throw 'Choose at least one shift.';
    final id = await controller.addMember(
      _input,
      _plan.toInput(),
      shifts: [for (final id in _shiftIds) (shiftId: id, seatId: _seatByShift[id])],
    );
    XLoaders.successSnackBar(title: 'Member added');
    final invoice = await ref.read(invoiceControllerProvider).latestFor(id);
    if (invoice != null && mounted) await XInvoiceSheets.paymentSuccess(context, invoice);
    if (mounted) context.pushReplacement(XRoutes.member(id));
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(currentLibraryProvider)!;
    ref.watch(membersProvider); // loaded for the duplicate mobile check
    final shifts = ref.watch(shiftsProvider).value ?? const <ShiftModel>[];
    final chosen = shifts.where((s) => _shiftIds.contains(s.id)).toList();
    final feePerMonth = chosen.fold<double>(0, (sum, s) => sum + s.defaultFee);
    final lockers = ref.watch(lockersProvider).value ?? const <LockerModel>[];
    final lockerHolders = ref.watch(lockerHoldersProvider).value ?? const <String, LockerHolder>{};
    final freeLockers = lockers
        .where((l) => !lockerHolders.containsKey(l.id) || l.id == widget.member?.lockerId)
        .toList();
    final canEditDetails = _isEditing ? library.can(StaffPermission.editMembers) : true;

    return Scaffold(
      appBar: XAppBar(title: Text(_isEditing ? 'Edit member' : 'Add member'), showBackArrow: true),
      body: SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Padding(
              padding: const EdgeInsets.all(XSizes.defaultSpace),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    /// Required details
                    const XSectionHeading(title: 'Member', showActionButton: false),
                    const SizedBox(height: XSizes.spaceBtwItems),
                    TextFormField(
                      controller: _fullName,
                      enabled: canEditDetails,
                      textCapitalization: TextCapitalization.words,
                      validator: (v) => XValidator.validateEmptyText('Full name', v),
                      decoration: const InputDecoration(prefixIcon: Icon(Iconsax.user), labelText: 'Full name *'),
                    ),
                    const SizedBox(height: XSizes.spaceBtwInputFields),
                    TextFormField(
                      controller: _mobile,
                      enabled: canEditDetails,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      // A student is name + mobile: two students cannot share a number (also enforced in the database).
                      validator: (value) {
                        final error = XValidator.validatePhoneNumber(value);
                        if (error != null) return error;
                        final other = MemberModel.withMobile(
                          ref.read(membersProvider).value ?? const [],
                          value!.trim(),
                          exceptId: widget.member?.id,
                        );
                        return other == null
                            ? null
                            : 'Already used by ${other.fullName}. Two students cannot share a mobile.';
                      },
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Iconsax.mobile),
                        prefixText: '+91 ',
                        labelText: 'Mobile *',
                      ),
                    ),
                    const SizedBox(height: XSizes.spaceBtwInputFields),
                    Text('Gender *', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: XSizes.sm),
                    SegmentedButton<Gender>(
                      emptySelectionAllowed: true,
                      segments: [for (final g in Gender.values) ButtonSegment(value: g, label: Text(g.label))],
                      selected: {?_gender},
                      onSelectionChanged: canEditDetails
                          ? (selection) => setState(() => _gender = selection.firstOrNull)
                          : null,
                    ),
                    const SizedBox(height: XSizes.spaceBtwSections),

                    /// Optional details
                    const XSectionHeading(title: 'More details (optional)', showActionButton: false),
                    const SizedBox(height: XSizes.spaceBtwItems),
                    TextFormField(
                      controller: _altMobile,
                      enabled: canEditDetails,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                      validator: XValidator.validateOptionalPhone,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Iconsax.call),
                        prefixText: '+91 ',
                        labelText: 'Alternate mobile',
                      ),
                    ),
                    const SizedBox(height: XSizes.spaceBtwInputFields),
                    TextFormField(
                      controller: _email,
                      enabled: canEditDetails,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      validator: (value) {
                        final error = XValidator.validateEmail(value);
                        if (error != null) return error;
                        final other = MemberModel.withEmail(
                          ref.read(membersProvider).value ?? const [],
                          value!,
                          exceptId: widget.member?.id,
                        );
                        return other == null
                            ? null
                            : 'Already used by ${other.fullName}. Each member needs their own email.';
                      },
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Iconsax.direct_right),
                        labelText: 'Email (Gmail) *',
                        helperText: 'The member signs in to the EDOX app with this email',
                      ),
                    ),
                    const SizedBox(height: XSizes.spaceBtwInputFields),
                    TextFormField(
                      controller: _address,
                      enabled: canEditDetails,
                      maxLines: 2,
                      decoration: const InputDecoration(prefixIcon: Icon(Iconsax.location), labelText: 'Address'),
                    ),
                    const SizedBox(height: XSizes.spaceBtwInputFields),
                    TextFormField(
                      controller: _aadhaar,
                      enabled: canEditDetails,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(12)],
                      validator: XValidator.validateOptionalAadhaar,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Iconsax.personalcard),
                        labelText: 'Aadhaar number',
                      ),
                    ),
                    const SizedBox(height: XSizes.spaceBtwSections),

                    /// Shifts, plan, fee, dates, payment, seat (new members only)
                    if (!_isEditing) ...[
                      const XSectionHeading(title: 'Shifts and plan', showActionButton: false),
                      const SizedBox(height: XSizes.spaceBtwItems),
                      if (shifts.isEmpty)
                        Text(
                          'Turn on the shifts you use in Settings > Shifts first.',
                          style: Theme.of(context).textTheme.titleMedium,
                        )
                      else
                        XShiftChips(
                          shifts: shifts,
                          selected: _shiftIds,
                          onChanged: (ids) => setState(() {
                            _shiftIds = ids;
                            _seatByShift = {for (final id in ids) id: _seatByShift[id]};
                            _plan.feeOverride = null;
                          }),
                        ),
                      const SizedBox(height: XSizes.spaceBtwInputFields),
                      XPlanFields(
                        draft: _plan,
                        feePerMonth: feePerMonth,
                        canEditFee: library.can(StaffPermission.editFees),
                        canEditDates: library.isOwner,
                        onChanged: () => setState(() {}),
                      ),
                      const SizedBox(height: XSizes.spaceBtwSections),

                      /// Seat
                      if (library.can(StaffPermission.assignSeats)) ...[
                        const XSectionHeading(title: 'Seat', showActionButton: false),
                        const SizedBox(height: XSizes.sm),
                        XShiftSeatPicker(
                          shifts: chosen,
                          from: _plan.start,
                          to: _plan.end,
                          seatByShift: _seatByShift,
                          onChanged: (value) => setState(() => _seatByShift = value),
                        ),
                        const SizedBox(height: XSizes.spaceBtwInputFields),
                      ],
                    ],

                    /// Locker and notes
                    if (lockers.isNotEmpty)
                      DropdownButtonFormField<String?>(
                        initialValue: _lockerId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Iconsax.lock_1),
                          labelText: 'Locker (optional)',
                        ),
                        items: [
                          const DropdownMenuItem(value: null, child: Text('No locker')),
                          for (final locker in freeLockers)
                            DropdownMenuItem(value: locker.id, child: Text(locker.label)),
                        ],
                        onChanged: canEditDetails ? (value) => setState(() => _lockerId = value) : null,
                      ),
                    const SizedBox(height: XSizes.spaceBtwInputFields),
                    TextFormField(
                      controller: _notes,
                      enabled: canEditDetails,
                      maxLines: 3,
                      decoration: const InputDecoration(prefixIcon: Icon(Iconsax.note), labelText: 'Notes'),
                    ),
                    const SizedBox(height: XSizes.spaceBtwSections),

                    XAsyncButton(
                      label: _isEditing
                          ? 'Save changes'
                          : 'Add member and collect ${XHelperFunctions.formatRupees(_plan.fee(feePerMonth))}',
                      errorTitle: _isEditing ? 'Could not save' : 'Could not add the member',
                      onPressed: canEditDetails ? _save : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
