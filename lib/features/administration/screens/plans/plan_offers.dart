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
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../data/repositories/administration/administration_repository.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../subscription/models/offer_models.dart';
import '../../../subscription/models/plan_models.dart';
import '../../controllers/administration_controller.dart';
import '../../models/admin_models.dart';

/// "05 Nov 2026, 11:59 PM" in India time.
String offerTime(DateTime time) => XHelperFunctions.formatInIndia(time, 'dd MMM yyyy, h:mm a');

/// Colour of an offer status chip.
Color offerStatusColor(OfferStatus status) => switch (status) {
  OfferStatus.active => XColors.success,
  OfferStatus.scheduled => XColors.info,
  OfferStatus.ended => XColors.darkGrey,
  OfferStatus.removed => XColors.error,
};

/// -- The badge on a plan in Administration: "Offer active till 05 Nov" or "Offer from 01 Nov", or nothing.
class XPlanOfferBadge extends StatelessWidget {
  const XPlanOfferBadge({super.key, required this.offers});

  /// This plan's offers.
  final List<PlanOffer> offers;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final active = offers.where((o) => o.statusAt(now) == OfferStatus.active).firstOrNull;
    final scheduled = offers.where((o) => o.statusAt(now) == OfferStatus.scheduled).firstOrNull;
    if (active == null && scheduled == null) return const SizedBox.shrink();
    return Wrap(
      spacing: XSizes.xs,
      runSpacing: XSizes.xs,
      children: [
        if (active != null)
          XStatusChip(
            key: const ValueKey('offer_badge_active'),
            label: 'Offer active till ${XHelperFunctions.formatInIndia(active.endsAt, 'dd MMM yyyy')}',
            color: XColors.pending,
          ),
        if (scheduled != null)
          XStatusChip(
            key: const ValueKey('offer_badge_scheduled'),
            label: 'Scheduled from ${XHelperFunctions.formatInIndia(scheduled.startsAt, 'dd MMM yyyy')}',
            color: XColors.info,
          ),
      ],
    );
  }
}

/// -- Administration > Plans > a plan > Offers: the active / scheduled offer (edit, remove, usage) and every past
/// offer. Only one offer per plan at a time (the server checks it).
class AdminPlanOffersScreen extends ConsumerWidget {
  const AdminPlanOffersScreen({super.key, required this.plan});

  final SubscriptionPlanModel plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final now = DateTime.now();

    return Scaffold(
      appBar: XAppBar(title: Text('Offers · ${plan.name}'), showBackArrow: true),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('new_offer'),
        onPressed: () => XOfferForm.show(context, plan),
        icon: const Icon(Iconsax.discount_shape),
        label: const Text('New offer'),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(adminOffersProvider.future),
        child: XAsyncView<List<PlanOffer>>(
          value: ref.watch(adminOffersProvider),
          onRetry: () => ref.invalidate(adminOffersProvider),
          builder: (all) {
            final offers = all.where((o) => o.planId == plan.id).toList();
            final open = offers.where(
              (o) => o.statusAt(now) == OfferStatus.active || o.statusAt(now) == OfferStatus.scheduled,
            );
            final past = offers.where((o) => !open.contains(o));
            return ListView(
              padding: const EdgeInsets.fromLTRB(XSizes.defaultSpace, XSizes.defaultSpace, XSizes.defaultSpace, 96),
              children: [
                /// Normal prices
                Text(
                  'Normal prices: ${plan.durations.map((m) => '${durationLabel(m)} ${XHelperFunctions.formatRupees(plan.prices[m]!)}').join(' · ')}',
                  style: textTheme.labelMedium,
                ),
                const SizedBox(height: XSizes.spaceBtwItems),

                /// Current and scheduled
                const XSectionHeading(title: 'Current offer', showActionButton: false),
                const SizedBox(height: XSizes.sm),
                if (open.isEmpty)
                  Text('No active or scheduled offer. Tap "New offer".', style: textTheme.labelMedium)
                else
                  for (final o in open) _OfferCard(plan: plan, offer: o, editable: true),
                const SizedBox(height: XSizes.spaceBtwSections),

                /// History
                const XSectionHeading(title: 'Past offers', showActionButton: false),
                const SizedBox(height: XSizes.sm),
                if (past.isEmpty)
                  Text('No past offers.', style: textTheme.labelMedium)
                else
                  for (final o in past) _OfferCard(plan: plan, offer: o, editable: false),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _OfferCard extends ConsumerWidget {
  const _OfferCard({required this.plan, required this.offer, required this.editable});

  final SubscriptionPlanModel plan;
  final PlanOffer offer;
  final bool editable;

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final ok = await XDialogs.confirm(
      context,
      title: 'Remove this offer?',
      message: '${plan.name} goes back to its normal price at once. The offer stays in the history.',
      confirmLabel: 'Remove',
    );
    if (!ok) return;
    await xRun(
      () async {
        await ref.read(administrationRepositoryProvider).removeOffer(offer.id);
        ref.invalidate(adminOffersProvider);
        ref.invalidate(adminAuditLogProvider);
      },
      errorTitle: 'Could not remove',
      success: 'Offer removed',
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final status = offer.status ?? offer.statusAt(DateTime.now());
    return Padding(
      padding: const EdgeInsets.only(bottom: XSizes.sm),
      child: XRoundedContainer(
        key: ValueKey('offer_card_${offer.id}'),
        showBorder: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(offer.label ?? 'Offer', style: textTheme.titleLarge)),
                XStatusChip(label: status.label, color: offerStatusColor(status)),
              ],
            ),
            const SizedBox(height: XSizes.xs),
            for (final e in (offer.offerPrices.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
              Text(
                '${durationLabel(e.key)}: ${plan.prices[e.key] == null ? '' : '${XHelperFunctions.formatRupees(plan.prices[e.key]!)} → '}'
                '${XHelperFunctions.formatRupees(e.value)}',
                style: textTheme.titleSmall,
              ),
            const SizedBox(height: XSizes.xs),
            Text('${offerTime(offer.startsAt)} → ${offerTime(offer.endsAt)}', style: textTheme.labelMedium),
            Text(
              'For: ${offer.target.label}'
              '${offer.target == OfferTarget.selected ? ' (${offer.targetLibraries.length})' : ''}'
              '${offer.notify ? ' · notified${offer.notifiedAt == null ? ' when it starts' : ''}' : ' · no notification'}',
              style: textTheme.labelMedium,
            ),
            if (offer.createdByName != null)
              Text(
                'Created by ${offer.createdByName}${offer.createdAt == null ? '' : ' · ${offerTime(offer.createdAt!)}'}',
                style: textTheme.labelSmall,
              ),
            const SizedBox(height: XSizes.xs),
            Text(
              '${offer.librariesPaid} librar${offer.librariesPaid == 1 ? 'y' : 'ies'} paid · '
              '${XHelperFunctions.formatRupees(offer.revenue)} revenue',
              style: textTheme.titleSmall!.copyWith(color: XColors.primary),
            ),
            Wrap(
              spacing: XSizes.xs,
              children: [
                TextButton.icon(
                  key: ValueKey('offer_report_${offer.id}'),
                  onPressed: () => XDialogs.sheet(
                    context,
                    title: 'Offer usage',
                    child: XOfferReport(offer: offer),
                  ),
                  icon: const Icon(Iconsax.chart_2, size: 18),
                  label: const Text('Usage'),
                ),
                if (editable) ...[
                  TextButton.icon(
                    key: ValueKey('offer_edit_${offer.id}'),
                    onPressed: () => XOfferForm.show(context, plan, offer: offer),
                    icon: const Icon(Iconsax.edit, size: 18),
                    label: const Text('Edit'),
                  ),
                  TextButton.icon(
                    key: ValueKey('offer_remove_${offer.id}'),
                    onPressed: () => _remove(context, ref),
                    icon: const Icon(Iconsax.trash, size: 18, color: XColors.error),
                    label: const Text('Remove', style: TextStyle(color: XColors.error)),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// -- Create or edit an offer: label, offer price per period, start and end (India time), who gets it, notify.
class XOfferForm {
  XOfferForm._();

  static Future<void> show(BuildContext context, SubscriptionPlanModel plan, {PlanOffer? offer}) => XDialogs.sheet(
    context,
    title: offer == null ? 'New offer · ${plan.name}' : 'Edit offer · ${plan.name}',
    child: _OfferForm(plan: plan, offer: offer),
  );

  /// Client check (the server checks the same): null = fine.
  static String? validatePrice(String? text, double normal) {
    final value = (text ?? '').trim();
    if (value.isEmpty) return null;
    final price = double.tryParse(value);
    if (price == null || price <= 0) return 'Must be more than ₹0';
    if (price >= normal) return 'Must be less than ${XHelperFunctions.formatRupees(normal)}';
    return null;
  }
}

class _OfferForm extends ConsumerStatefulWidget {
  const _OfferForm({required this.plan, this.offer});

  final SubscriptionPlanModel plan;
  final PlanOffer? offer;

  @override
  ConsumerState<_OfferForm> createState() => _OfferFormState();
}

class _OfferFormState extends ConsumerState<_OfferForm> {
  final _formKey = GlobalKey<FormState>();
  late final _label = TextEditingController(text: widget.offer?.label ?? 'New offer');
  late final Map<int, TextEditingController> _prices = {
    for (final m in widget.plan.durations)
      m: TextEditingController(text: widget.offer?.offerPrices[m]?.toStringAsFixed(0) ?? ''),
  };
  late DateTime? _startsAt = widget.offer?.startsAt;
  late DateTime? _endsAt = widget.offer?.endsAt;
  late OfferTarget _target = widget.offer?.target ?? OfferTarget.all;
  late final Set<String> _libraries = {...?widget.offer?.targetLibraries};
  late bool _notify = widget.offer?.notify ?? true;
  String? _error;

  bool get _started => widget.offer != null && !DateTime.now().isBefore(widget.offer!.startsAt);

  @override
  void dispose() {
    _label.dispose();
    for (final c in _prices.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Date, then time (India time).
  Future<DateTime?> _pickDateTime(DateTime? current) async {
    final initial = XHelperFunctions.toIndiaTime(current ?? DateTime.now().add(const Duration(days: 7)));
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: XHelperFunctions.todayInIndia(),
      lastDate: XHelperFunctions.todayInIndia().add(const Duration(days: 730)),
    );
    if (date == null || !mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: current == null ? const TimeOfDay(hour: 23, minute: 59) : TimeOfDay.fromDateTime(initial),
    );
    if (time == null) return null;
    // The picked wall-clock time is India time.
    return DateTime.utc(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    ).subtract(XHelperFunctions.indiaUtcOffset);
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;
    final prices = <int, double>{
      for (final e in _prices.entries)
        if (e.value.text.trim().isNotEmpty) e.key: double.parse(e.value.text.trim()),
    };
    final now = DateTime.now();
    String? problem;
    if (prices.isEmpty) problem = 'Enter an offer price for at least one period.';
    if (_endsAt == null) problem ??= 'Choose when the offer ends.';
    if (_endsAt != null && !_endsAt!.isAfter(now)) problem ??= 'The end must be in the future.';
    if (_endsAt != null && _startsAt != null && !_endsAt!.isAfter(_startsAt!)) {
      problem ??= 'The end must be after the start.';
    }
    if (_target == OfferTarget.selected && _libraries.isEmpty) problem ??= 'Choose at least one library.';
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final navigator = Navigator.of(context);
    await ref
        .read(administrationRepositoryProvider)
        .saveOffer(
          offerId: widget.offer?.id,
          planId: widget.plan.id!,
          prices: prices,
          label: _label.text,
          startsAt: _startsAt,
          endsAt: _endsAt!,
          target: _target,
          libraries: _libraries.toList(),
          notify: _notify,
        );
    ref.invalidate(adminOffersProvider);
    ref.invalidate(adminAuditLogProvider);
    XLoaders.successSnackBar(title: widget.offer == null ? 'Offer created' : 'Offer saved');
    if (navigator.mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final plan = widget.plan;

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          /// Label
          TextFormField(
            key: const ValueKey('offer_label'),
            controller: _label,
            decoration: const InputDecoration(prefixIcon: Icon(Iconsax.tag), labelText: 'Label (optional)'),
          ),
          const SizedBox(height: XSizes.spaceBtwItems),

          /// Prices per period
          Text('Offer price', style: textTheme.titleMedium),
          Text('Leave a period empty to keep its normal price.', style: textTheme.labelMedium),
          const SizedBox(height: XSizes.sm),
          for (final m in plan.durations) ...[
            TextFormField(
              key: ValueKey('offer_price_$m'),
              controller: _prices[m],
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: (v) => XOfferForm.validatePrice(v, plan.prices[m]!),
              decoration: InputDecoration(
                prefixText: '₹ ',
                labelText: durationLabel(m),
                helperText: 'Normal ${XHelperFunctions.formatRupees(plan.prices[m]!)}',
              ),
            ),
            const SizedBox(height: XSizes.sm),
          ],
          const SizedBox(height: XSizes.sm),

          /// Dates
          Text('When', style: textTheme.titleMedium),
          const SizedBox(height: XSizes.sm),
          OutlinedButton.icon(
            key: const ValueKey('offer_start'),
            onPressed: _started
                ? null
                : () async {
                    final picked = await _pickDateTime(_startsAt);
                    if (picked != null) setState(() => _startsAt = picked);
                  },
            icon: const Icon(Iconsax.calendar_1, size: 18),
            label: Text(
              _started
                  ? 'Started ${offerTime(widget.offer!.startsAt)}'
                  : _startsAt == null
                  ? 'Starts now (tap to schedule)'
                  : 'Starts ${offerTime(_startsAt!)}',
            ),
          ),
          if (!_started && _startsAt != null)
            TextButton(onPressed: () => setState(() => _startsAt = null), child: const Text('Start now instead')),
          const SizedBox(height: XSizes.sm),
          OutlinedButton.icon(
            key: const ValueKey('offer_end'),
            onPressed: () async {
              final picked = await _pickDateTime(_endsAt);
              if (picked != null) setState(() => _endsAt = picked);
            },
            icon: const Icon(Iconsax.calendar_tick, size: 18),
            label: Text(_endsAt == null ? 'Choose the end date and time' : 'Ends ${offerTime(_endsAt!)}'),
          ),
          const SizedBox(height: XSizes.spaceBtwItems),

          /// Who gets it
          Text('Who gets it', style: textTheme.titleMedium),
          const SizedBox(height: XSizes.xs),
          Wrap(
            spacing: XSizes.sm,
            runSpacing: XSizes.sm,
            children: [
              for (final t in OfferTarget.values)
                ChoiceChip(
                  key: ValueKey('offer_target_${t.value}'),
                  label: Text(t.label),
                  selected: _target == t,
                  onSelected: (_) => setState(() => _target = t),
                ),
            ],
          ),
          if (_target == OfferTarget.selected) ...[
            const SizedBox(height: XSizes.sm),
            _LibraryPicker(selected: _libraries, onChanged: () => setState(() {})),
          ],
          const SizedBox(height: XSizes.sm),

          /// Notify
          SwitchListTile(
            key: const ValueKey('offer_notify'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Notify library owners'),
            subtitle: const Text('An in-app notification when the offer starts.'),
            value: _notify,
            onChanged: (v) => setState(() => _notify = v),
          ),

          if (_error != null) ...[
            XRoundedContainer(
              key: const ValueKey('offer_error'),
              backgroundColor: XColors.error.withValues(alpha: 0.12),
              child: Text(_error!, style: textTheme.titleSmall),
            ),
            const SizedBox(height: XSizes.sm),
          ],
          XAsyncButton(
            key: const ValueKey('offer_save'),
            label: widget.offer == null ? 'Create offer' : 'Save offer',
            icon: Iconsax.tick_circle,
            errorTitle: 'Could not save the offer',
            onPressed: _save,
          ),
        ],
      ),
    );
  }
}

/// -- Pick libraries for a "Selected libraries" offer (search by name or owner).
class _LibraryPicker extends ConsumerStatefulWidget {
  const _LibraryPicker({required this.selected, required this.onChanged});

  final Set<String> selected;
  final VoidCallback onChanged;

  @override
  ConsumerState<_LibraryPicker> createState() => _LibraryPickerState();
}

class _LibraryPickerState extends ConsumerState<_LibraryPicker> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    return XAsyncView<List<AdminLibraryModel>>(
      value: ref.watch(adminLibrariesProvider),
      onRetry: () => ref.invalidate(adminLibrariesProvider),
      builder: (libraries) {
        final shown = libraries.where((l) => l.matchesSearch(_search)).take(50).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('offer_library_search'),
              onChanged: (v) => setState(() => _search = v),
              decoration: InputDecoration(
                prefixIcon: const Icon(Iconsax.search_normal),
                hintText: 'Search libraries (${widget.selected.length} chosen)',
              ),
            ),
            for (final l in shown)
              CheckboxListTile(
                key: ValueKey('offer_library_${l.id}'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: widget.selected.contains(l.id),
                title: Text(l.name, overflow: TextOverflow.ellipsis),
                subtitle: Text(l.statusLabel),
                onChanged: (v) {
                  v == true ? widget.selected.add(l.id) : widget.selected.remove(l.id);
                  widget.onChanged();
                  setState(() {});
                },
              ),
          ],
        );
      },
    );
  }
}

/// -- Usage of one offer: libraries that paid with it, revenue, price cut given, and each payment.
class XOfferReport extends ConsumerWidget {
  const XOfferReport({super.key, required this.offer});

  final PlanOffer offer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final money = XHelperFunctions.formatRupees;
    return XAsyncView<OfferReport>(
      value: ref.watch(offerReportProvider(offer.id)),
      onRetry: () => ref.invalidate(offerReportProvider(offer.id)),
      builder: (r) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(offer.label ?? 'Offer', style: textTheme.titleLarge),
          const SizedBox(height: XSizes.sm),
          XInfoRow(label: 'Libraries paid', value: '${r.librariesPaid}', icon: Iconsax.building_4),
          XInfoRow(label: 'Revenue', value: money(r.revenue), icon: Iconsax.money_recive),
          XInfoRow(label: 'Price cut given', value: money(r.savings), icon: Iconsax.discount_shape),
          const SizedBox(height: XSizes.sm),
          if (r.payments.isEmpty)
            Text('No payments with this offer yet.', style: textTheme.labelMedium)
          else
            for (final p in r.payments)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(p.libraryName),
                subtitle: Text(
                  [
                    if (p.paidAt != null) XHelperFunctions.formatDateTime(p.paidAt!),
                    if (p.months != null) '${p.months} month${p.months == 1 ? '' : 's'}',
                  ].join(' · '),
                ),
                trailing: Text(money(p.amount), style: textTheme.titleSmall),
              ),
        ],
      ),
    );
  }
}

/// -- The Offer section of the plan form: the current or scheduled offer and "Manage offers". A new plan gets
/// offers after it is saved.
class XPlanOfferSection extends ConsumerWidget {
  const XPlanOfferSection({super.key, required this.plan});

  /// Null while creating a new plan.
  final SubscriptionPlanModel? plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final p = plan;
    return XRoundedContainer(
      key: const ValueKey('plan_offer_section'),
      showBorder: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Iconsax.discount_shape, color: XColors.pending),
              const SizedBox(width: XSizes.sm),
              Expanded(child: Text('Offer', style: textTheme.titleMedium)),
            ],
          ),
          const SizedBox(height: XSizes.xs),
          if (p == null)
            Text('Save the plan first, then add an offer to it.', style: textTheme.labelMedium)
          else ...[
            XPlanOfferBadge(
              offers: (ref.watch(adminOffersProvider).value ?? const <PlanOffer>[])
                  .where((o) => o.planId == p.id)
                  .toList(),
            ),
            Text(
              'A lower price for a time, for all or some libraries. The plan goes back to its normal price when it ends.',
              style: textTheme.labelMedium,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('manage_offers'),
                onPressed: () =>
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AdminPlanOffersScreen(plan: p))),
                icon: const Icon(Iconsax.arrow_right_3, size: 18),
                label: const Text('Manage offers'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
