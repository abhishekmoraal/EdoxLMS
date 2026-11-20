import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../data/repositories/administration/administration_repository.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../../utils/validators/validation.dart';
import '../../../subscription/models/plan_models.dart';
import '../../controllers/administration_controller.dart';

/// -- Create / edit a plan. Pricing: fixed, base + per extra seat (e.g. ₹149/month incl. 20 seats, then ₹5 per seat),
/// or seat-range slabs (1-100, 101-200 ...). Each duration (monthly, quarterly, 6 months, 1 year) has its own price;
/// leave a price empty to not offer that duration.
class AdminPlanFormScreen extends ConsumerStatefulWidget {
  const AdminPlanFormScreen({super.key, this.plan});

  final SubscriptionPlanModel? plan;

  @override
  ConsumerState<AdminPlanFormScreen> createState() => _AdminPlanFormScreenState();
}

class _SlabRow {
  _SlabRow({String min = '', String max = '', Map<int, double> prices = const {}})
    : min = TextEditingController(text: min),
      max = TextEditingController(text: max),
      prices = {for (final m in planDurations) m: TextEditingController(text: prices[m]?.toStringAsFixed(0) ?? '')};

  final TextEditingController min, max;
  final Map<int, TextEditingController> prices;

  void dispose() {
    min.dispose();
    max.dispose();
    for (final c in prices.values) {
      c.dispose();
    }
  }
}

class _AdminPlanFormScreenState extends ConsumerState<AdminPlanFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _plan = widget.plan;
  late final _name = TextEditingController(text: _plan?.name);
  late final _description = TextEditingController(text: _plan?.description);
  late final _includedSeats = TextEditingController(text: _plan?.includedSeats?.toString() ?? '');
  late final _maxSeats = TextEditingController(text: _plan?.maxSeats?.toString() ?? '');
  late final _sortOrder = TextEditingController(text: '${_plan?.sortOrder ?? 0}');
  late final _prices = {
    for (final m in planDurations) m: TextEditingController(text: _plan?.prices[m]?.toStringAsFixed(0) ?? ''),
  };
  late final _extraPrices = {
    for (final m in planDurations) m: TextEditingController(text: _plan?.extraSeatPrices[m]?.toStringAsFixed(0) ?? ''),
  };
  late final List<_SlabRow> _slabs = [
    for (final s in _plan?.slabs ?? const <PlanSlab>[])
      _SlabRow(min: '${s.minSeats}', max: '${s.maxSeats}', prices: s.prices),
  ];
  late PricingType _type = _plan?.pricingType ?? PricingType.basePlusSeat;
  late bool _active = _plan?.isActive ?? true;

  @override
  void dispose() {
    for (final c in [
      _name,
      _description,
      _includedSeats,
      _maxSeats,
      _sortOrder,
      ..._prices.values,
      ..._extraPrices.values,
    ]) {
      c.dispose();
    }
    for (final s in _slabs) {
      s.dispose();
    }
    super.dispose();
  }

  Map<int, double> _read(Map<int, TextEditingController> fields) => {
    for (final entry in fields.entries)
      if (double.tryParse(entry.value.text.trim()) != null) entry.key: double.parse(entry.value.text.trim()),
  };

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final slabs = [
      for (final s in _slabs)
        PlanSlab(minSeats: int.parse(s.min.text), maxSeats: int.parse(s.max.text), prices: _read(s.prices)),
    ]..sort((a, b) => a.minSeats.compareTo(b.minSeats));
    if (_type == PricingType.slab) {
      if (slabs.isEmpty) throw 'Add at least one seat range.';
      for (var i = 0; i < slabs.length; i++) {
        if (slabs[i].maxSeats < slabs[i].minSeats) throw 'In a seat range, "to" must be at least "from".';
        if (i > 0 && slabs[i].minSeats <= slabs[i - 1].maxSeats) throw 'Seat ranges must not overlap.';
        if (slabs[i].prices.isEmpty) throw 'Give every seat range at least one price.';
      }
    } else if (_read(_prices).isEmpty) {
      throw 'Enter a price for at least one duration.';
    }

    await ref
        .read(administrationRepositoryProvider)
        .savePlan(
          SubscriptionPlanModel(
            id: _plan?.id,
            name: _name.text,
            description: _description.text,
            pricingType: _type,
            prices: _type == PricingType.slab ? const {} : _read(_prices),
            includedSeats: _type == PricingType.basePlusSeat ? int.tryParse(_includedSeats.text) ?? 0 : null,
            extraSeatPrices: _type == PricingType.basePlusSeat ? _read(_extraPrices) : const {},
            slabs: _type == PricingType.slab ? slabs : const [],
            maxSeats: _type == PricingType.slab ? null : int.tryParse(_maxSeats.text),
            isActive: _active,
            sortOrder: int.tryParse(_sortOrder.text) ?? 0,
          ),
        );
    ref.invalidate(adminPlansProvider);
    XLoaders.successSnackBar(title: 'Plan saved');
    if (mounted) context.pop();
  }

  Widget _priceFields(Map<int, TextEditingController> fields, String label) {
    return Wrap(
      spacing: XSizes.sm,
      runSpacing: XSizes.sm,
      children: [
        for (final m in planDurations)
          SizedBox(
            width: 150,
            child: TextFormField(
              controller: fields[m],
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: InputDecoration(prefixText: '₹ ', labelText: '$label ${durationLabel(m).toLowerCase()}'),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final digits = [FilteringTextInputFormatter.digitsOnly];

    return Scaffold(
      appBar: XAppBar(title: Text(_plan == null ? 'New plan' : 'Edit plan'), showBackArrow: true),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(XSizes.defaultSpace),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _name,
                validator: (v) => XValidator.validateMinLength('Plan name', v, 2),
                decoration: const InputDecoration(prefixIcon: Icon(Iconsax.crown_1), labelText: 'Plan name'),
              ),
              const SizedBox(height: XSizes.spaceBtwInputFields),
              TextFormField(
                controller: _description,
                decoration: const InputDecoration(prefixIcon: Icon(Iconsax.note), labelText: 'Description (optional)'),
              ),
              const SizedBox(height: XSizes.spaceBtwInputFields),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _active,
                onChanged: (v) => setState(() => _active = v),
                title: const Text('Plan is on (libraries can buy it)'),
              ),
              TextFormField(
                controller: _sortOrder,
                keyboardType: TextInputType.number,
                inputFormatters: digits,
                decoration: const InputDecoration(prefixIcon: Icon(Iconsax.sort), labelText: 'Order in the list'),
              ),
              const SizedBox(height: XSizes.spaceBtwSections),

              /// Pricing type
              const XSectionHeading(title: 'Pricing', showActionButton: false),
              const SizedBox(height: XSizes.sm),
              RadioGroup<PricingType>(
                groupValue: _type,
                onChanged: (v) => setState(() => _type = v!),
                child: Column(
                  children: [
                    for (final type in PricingType.values)
                      RadioListTile<PricingType>(contentPadding: EdgeInsets.zero, value: type, title: Text(type.label)),
                  ],
                ),
              ),
              const SizedBox(height: XSizes.sm),

              if (_type == PricingType.fixed) ...[
                Text('Price for each duration (empty = not offered)', style: textTheme.labelMedium),
                const SizedBox(height: XSizes.sm),
                _priceFields(_prices, 'Price'),
              ],
              if (_type == PricingType.basePlusSeat) ...[
                TextFormField(
                  controller: _includedSeats,
                  keyboardType: TextInputType.number,
                  inputFormatters: digits,
                  validator: (v) => XValidator.validateInt('Included seats', v, 0, 100000),
                  decoration: const InputDecoration(labelText: 'Seats included in the base price'),
                ),
                const SizedBox(height: XSizes.spaceBtwInputFields),
                Text('Base price', style: textTheme.titleMedium),
                const SizedBox(height: XSizes.sm),
                _priceFields(_prices, 'Base'),
                const SizedBox(height: XSizes.spaceBtwInputFields),
                Text('Price of each extra seat', style: textTheme.titleMedium),
                const SizedBox(height: XSizes.sm),
                _priceFields(_extraPrices, 'Per seat'),
              ],
              if (_type != PricingType.slab) ...[
                const SizedBox(height: XSizes.spaceBtwInputFields),
                TextFormField(
                  controller: _maxSeats,
                  keyboardType: TextInputType.number,
                  inputFormatters: digits,
                  decoration: const InputDecoration(
                    labelText: 'Seat limit (empty = no limit)',
                    helperText: 'Libraries cannot add more seats than this on this plan',
                  ),
                ),
              ],
              if (_type == PricingType.slab) ...[
                Text(
                  'Seat ranges; the library pays the price of the range its seat count is in, and '
                  'cannot add seats beyond that range.',
                  style: textTheme.labelMedium,
                ),
                const SizedBox(height: XSizes.sm),
                for (final slab in _slabs) ...[
                  XRoundedContainer(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: slab.min,
                                keyboardType: TextInputType.number,
                                inputFormatters: digits,
                                validator: (v) => XValidator.validateInt('From', v, 1, 100000),
                                decoration: const InputDecoration(labelText: 'From seats'),
                              ),
                            ),
                            const SizedBox(width: XSizes.sm),
                            Expanded(
                              child: TextFormField(
                                controller: slab.max,
                                keyboardType: TextInputType.number,
                                inputFormatters: digits,
                                validator: (v) => XValidator.validateInt('To', v, 1, 100000),
                                decoration: const InputDecoration(labelText: 'To seats'),
                              ),
                            ),
                            IconButton(
                              onPressed: () => setState(() {
                                _slabs.remove(slab);
                                slab.dispose();
                              }),
                              icon: const Icon(Iconsax.trash, color: XColors.error),
                            ),
                          ],
                        ),
                        const SizedBox(height: XSizes.sm),
                        _priceFields(slab.prices, 'Price'),
                      ],
                    ),
                  ),
                  const SizedBox(height: XSizes.sm),
                ],
                OutlinedButton.icon(
                  onPressed: () => setState(() => _slabs.add(_SlabRow())),
                  icon: const Icon(Iconsax.add),
                  label: const Text('Add seat range'),
                ),
              ],
              const SizedBox(height: XSizes.spaceBtwSections),
              XAsyncButton(label: 'Save plan', onPressed: _save),
            ],
          ),
        ),
      ),
    );
  }
}
