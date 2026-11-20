import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../seats/controllers/seat_controller.dart';
import 'widgets/plans_view.dart';

/// -- Upgrade: choose how many seats you need, then a plan that fits.
class PlansScreen extends ConsumerStatefulWidget {
  const PlansScreen({super.key, this.reason});

  /// e.g. "Upgrade your plan. You cannot add more seats."
  final String? reason;

  @override
  ConsumerState<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends ConsumerState<PlansScreen> {
  final _seats = TextEditingController();
  int? _wantedSeats;

  @override
  void dispose() {
    _seats.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final currentSeats = ref.watch(seatsProvider).value?.length ?? 0;

    return Scaffold(
      appBar: const XAppBar(title: Text('Plans'), showBackArrow: true),
      body: ListView(
        padding: const EdgeInsets.all(XSizes.defaultSpace),
        children: [
          if (widget.reason != null) ...[
            Text(widget.reason!, style: textTheme.titleLarge),
            const SizedBox(height: XSizes.spaceBtwItems),
          ],
          Text('You have $currentSeats seats now. How many seats do you need?', style: textTheme.labelMedium),
          const SizedBox(height: XSizes.sm),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _seats,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Iconsax.element_3),
                    labelText: 'Seats needed',
                    hintText: '$currentSeats',
                  ),
                ),
              ),
              const SizedBox(width: XSizes.sm),
              OutlinedButton(
                onPressed: () => setState(() => _wantedSeats = int.tryParse(_seats.text)),
                child: const Text('Show plans'),
              ),
            ],
          ),
          const SizedBox(height: XSizes.spaceBtwSections),
          XPlansView(key: ValueKey(_wantedSeats), wantedSeats: _wantedSeats),
        ],
      ),
    );
  }
}
