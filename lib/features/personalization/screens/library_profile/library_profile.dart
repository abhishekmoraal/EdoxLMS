import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../../utils/validators/validation.dart';
import '../../../library/controllers/library_controller.dart';

/// -- Settings > Library profile: name, address and location.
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
            children: [
              TextFormField(
                controller: _name,
                validator: (v) => XValidator.validateMinLength('Library name', v, 2),
                decoration: const InputDecoration(prefixIcon: Icon(Iconsax.book_1), labelText: 'Library name'),
              ),
              const SizedBox(height: XSizes.spaceBtwInputFields),
              TextFormField(
                controller: _address,
                maxLines: 2,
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
              XAsyncButton(
                label: 'Save',
                onPressed: () async {
                  if (!_formKey.currentState!.validate()) return;
                  await ref
                      .read(libraryControllerProvider)
                      .updateProfile(_library.id, name: _name.text, address: _address.text, location: _location.text);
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
