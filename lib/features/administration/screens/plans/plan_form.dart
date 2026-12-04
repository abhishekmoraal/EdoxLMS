import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../data/repositories/administration/administration_repository.dart';
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../../utils/validators/validation.dart';
import '../../../subscription/models/plan_models.dart';
import '../../controllers/administration_controller.dart';
import 'plan_offers.dart';

/// -- Create / edit a plan: name, included seats, a price for each period (monthly, quarterly, 6 months, 1 year;
/// leave one empty to not sell it), extra seats on or off with a fee per seat per month and an optional maximum,
/// and on / off. Price changes apply only to new purchases and renewals.
class AdminPlanFormScreen extends ConsumerStatefulWidget {
  const AdminPlanFormScreen({super.key, this.plan});

  final SubscriptionPlanModel? plan;

  @override
  ConsumerState<AdminPlanFormScreen> createState() => _AdminPlanFormScreenState();
}

class _AdminPlanFormScreenState extends ConsumerState<AdminPlanFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _plan = widget.plan;
  late final _name = TextEditingController(text: _plan?.name);
  late final _description = TextEditingController(text: _plan?.description);
  late final _includedSeats = TextEditingController(text: '${_plan?.includedSeats ?? 50}');
  late final _fee = TextEditingController(text: _plan == null ? '' : _money(_plan.extraSeatFee));
  late final _maxExtra = TextEditingController(text: _plan?.maxExtraSeats?.toString() ?? '');
  late final _sortOrder = TextEditingController(text: '${_plan?.sortOrder ?? 0}');
  late final _prices = {
    for (final m in planDurations)
      m: TextEditingController(text: _plan?.prices[m] == null ? '' : _money(_plan!.prices[m]!)),
  };
  late bool _active = _plan?.isActive ?? true;
  late bool _allowExtra = _plan?.allowExtraSeats ?? true;

  static String _money(double value) => value == value.roundToDouble() ? value.toStringAsFixed(0) : '$value';

  @override
  void dispose() {
    for (final c in [_name, _description, _includedSeats, _fee, _maxExtra, _sortOrder, ..._prices.values]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The plan as entered (null prices are left out).
  SubscriptionPlanModel _read() => SubscriptionPlanModel(
    id: _plan?.id,
    name: _name.text,
    description: _description.text,
    prices: {
      for (final e in _prices.entries)
        if (e.value.text.trim().isNotEmpty) e.key: double.parse(e.value.text.trim()),
    },
    includedSeats: int.parse(_includedSeats.text),
    allowExtraSeats: _allowExtra,
    extraSeatFee: _allowExtra ? double.tryParse(_fee.text.trim()) ?? 0 : 0,
    maxExtraSeats: _allowExtra && _maxExtra.text.trim().isNotEmpty ? int.parse(_maxExtra.text.trim()) : null,
    isActive: _active,
    sortOrder: int.tryParse(_sortOrder.text) ?? 0,
  );

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final plan = _read();
    if (plan.prices.isEmpty) throw 'Enter a price for at least one period.';
    await ref.read(administrationRepositoryProvider).savePlan(plan);
    ref.invalidate(adminPlansProvider);
    XLoaders.successSnackBar(title: 'Plan saved', message: 'New prices apply to new purchases and renewals.');
    if (mounted) context.pop();
  }

  String? _price(String? v) {
    final text = (v ?? '').trim();
    if (text.isEmpty) return null;
    final value = double.tryParse(text);
    return value == null || value < 0 ? 'Enter a price' : null;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final digits = [FilteringTextInputFormatter.digitsOnly];
    final decimals = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];

    return Scaffold(
      appBar: XAppBar(title: Text(_plan == null ? 'New plan' : 'Edit plan'), showBackArrow: true),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(XSizes.defaultSpace),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  /// Plan
                  TextFormField(
                    controller: _name,
                    validator: (v) => XValidator.validateMinLength('Plan name', v, 2),
                    decoration: const InputDecoration(prefixIcon: Icon(Iconsax.crown_1), labelText: 'Plan name'),
                  ),
                  const SizedBox(height: XSizes.spaceBtwInputFields),
                  TextFormField(
                    controller: _description,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Iconsax.note),
                      labelText: 'Description (optional)',
                    ),
                  ),
                  const SizedBox(height: XSizes.spaceBtwInputFields),
                  TextFormField(
                    controller: _includedSeats,
                    keyboardType: TextInputType.number,
                    inputFormatters: digits,
                    validator: (v) => XValidator.validateInt('Included seats', v, 1, 100000),
                    decoration: const InputDecoration(prefixIcon: Icon(Iconsax.element_3), labelText: 'Included seats'),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _active,
                    onChanged: (v) => setState(() => _active = v),
                    title: const Text('Active (libraries can buy it)'),
                  ),
                  TextFormField(
                    controller: _sortOrder,
                    keyboardType: TextInputType.number,
                    inputFormatters: digits,
                    decoration: const InputDecoration(prefixIcon: Icon(Iconsax.sort), labelText: 'Order in the list'),
                  ),
                  const SizedBox(height: XSizes.spaceBtwSections),

                  /// Prices
                  const XSectionHeading(title: 'Price per period', showActionButton: false),
                  Text('Leave a period empty to not sell it.', style: textTheme.labelMedium),
                  const SizedBox(height: XSizes.sm),
                  Wrap(
                    spacing: XSizes.sm,
                    runSpacing: XSizes.sm,
                    children: [
                      for (final m in planDurations)
                        SizedBox(
                          width: 150,
                          child: TextFormField(
                            key: ValueKey('price_$m'),
                            controller: _prices[m],
                            keyboardType: TextInputType.number,
                            inputFormatters: decimals,
                            validator: _price,
                            decoration: InputDecoration(prefixText: '₹ ', labelText: durationLabel(m)),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: XSizes.spaceBtwSections),

                  /// Extra seats
                  const XSectionHeading(title: 'Extra seats', showActionButton: false),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _allowExtra,
                    onChanged: (v) => setState(() => _allowExtra = v),
                    title: const Text('Allow extra seats'),
                    subtitle: const Text('Above the included seats, priced for the days left in the plan.'),
                  ),
                  if (_allowExtra) ...[
                    TextFormField(
                      controller: _fee,
                      keyboardType: TextInputType.number,
                      inputFormatters: decimals,
                      validator: (v) => double.tryParse((v ?? '').trim()) == null ? 'Enter the fee' : null,
                      decoration: const InputDecoration(
                        prefixText: '₹ ',
                        prefixIcon: Icon(Iconsax.money),
                        labelText: 'Fee per extra seat per month',
                      ),
                    ),
                    const SizedBox(height: XSizes.spaceBtwInputFields),
                    TextFormField(
                      controller: _maxExtra,
                      keyboardType: TextInputType.number,
                      inputFormatters: digits,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Iconsax.maximize_4),
                        labelText: 'Maximum extra seats (optional)',
                        helperText: 'Empty means no maximum.',
                      ),
                    ),
                  ],
                  const SizedBox(height: XSizes.spaceBtwSections),

                  /// Offer
                  XPlanOfferSection(plan: widget.plan),
                  const SizedBox(height: XSizes.spaceBtwSections),
                  XAsyncButton(label: 'Save plan', icon: Iconsax.tick_circle, onPressed: _save),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
