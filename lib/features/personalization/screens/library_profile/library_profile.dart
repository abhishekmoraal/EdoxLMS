import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/form/location_capture.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/device/location_helper.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../../utils/validators/validation.dart';
import '../../../library/controllers/library_controller.dart';

/// -- Settings > Library profile: name, address, location and the GPS point used by QR attendance (captured with
/// "Use current location" / "Recapture", as in library setup).
class LibraryProfileScreen extends ConsumerStatefulWidget {
  const LibraryProfileScreen({super.key});

  @override
  ConsumerState<LibraryProfileScreen> createState() => _LibraryProfileScreenState();
}

class _LibraryProfileScreenState extends ConsumerState<LibraryProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _library = ref.read(currentLibraryProvider)!;
  late final _name = TextEditingController(text: _library.name);
  late final _address = TextEditingController(text: _library.address);
  late final _location = TextEditingController(text: _library.location);

  /// The saved point, or the one just captured (saved with "Save").
  late XGpsPoint? _point = _library.hasGpsLocation ? XGpsPoint(_library.latitude!, _library.longitude!) : null;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _location.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const XAppBar(title: Text('Library profile'), showBackArrow: true),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(XSizes.defaultSpace),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _name,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (v) => XValidator.validateMinLength('Library name', v, 2),
                decoration: const InputDecoration(prefixIcon: Icon(Iconsax.book_1), labelText: 'Library name'),
              ),
              const SizedBox(height: XSizes.spaceBtwInputFields),
              TextFormField(
                controller: _address,
                maxLines: 2,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (v) => XValidator.validateMinLength('Full address', v, 5),
                decoration: const InputDecoration(prefixIcon: Icon(Iconsax.location), labelText: 'Full address'),
              ),
              const SizedBox(height: XSizes.spaceBtwInputFields),
              TextFormField(
                controller: _location,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Iconsax.map),
                  labelText: 'Location',
                  helperText: 'Area and city, or a Google Maps link',
                ),
              ),
              const SizedBox(height: XSizes.spaceBtwSections),

              /// GPS
              Text('Library GPS location', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: XSizes.sm),
              XLocationCapture(point: _point, onCaptured: (p) => setState(() => _point = p)),
              const SizedBox(height: XSizes.spaceBtwSections),
              XAsyncButton(
                label: 'Save',
                onPressed: () async {
                  if (!_formKey.currentState!.validate()) return;
                  await ref
                      .read(libraryControllerProvider)
                      .updateProfile(
                        _library.id,
                        name: _name.text,
                        address: _address.text,
                        location: _location.text,
                        latitude: _point?.latitude,
                        longitude: _point?.longitude,
                      );
                  XLoaders.successSnackBar(title: 'Library profile saved');
                  if (context.mounted) context.pop();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
