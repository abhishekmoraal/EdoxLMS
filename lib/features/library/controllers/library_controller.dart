import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/guest/demo_data.dart';
import '../../../data/repositories/guest/guest_mode.dart';
import '../../../data/repositories/library/library_repository.dart';
import '../../../utils/constants/enums.dart';
import '../../authentication/controllers/auth_controller.dart';
import '../models/library_model.dart';
import '../models/staff_member_model.dart';
import 'onboarding_controller.dart';

export 'onboarding_controller.dart';

/// -- Libraries the signed-in user owns or works at.
final myLibrariesProvider = FutureProvider<List<LibraryModel>>((ref) async {
  final userId = ref.watch(currentUserIdProvider);
  // Guests get the demo library from the guest backend (dataClientProvider).
  if (userId == null && !ref.watch(guestModeProvider)) return const [];
  return ref.watch(libraryRepositoryProvider).fetchMyLibraries();
});

/// -- The library of the open role (null in Administration or while the role picker is shown).
final selectedLibraryIdProvider = Provider<String?>((ref) => ref.watch(resolvedRoleProvider)?.libraryId);

/// -- Administration's read-only view of a library (support). Null when not in use.
final supportLibraryProvider = NotifierProvider<SupportLibraryController, LibraryModel?>(SupportLibraryController.new);

class SupportLibraryController extends Notifier<LibraryModel?> {
  @override
  LibraryModel? build() => null;

  void open(LibraryModel library) => state = library.copyWith(role: LibraryRole.support);

  void close() => state = null;
}

/// -- The library that is open in the app.
final currentLibraryProvider = Provider<LibraryModel?>((ref) {
  final support = ref.watch(supportLibraryProvider);
  if (support != null) return support;
  final selected = ref.watch(selectedLibraryIdProvider);
  if (selected == null) return null;
  final libraries = ref.watch(myLibrariesProvider).value ?? const [];
  final library = libraries.where((library) => library.id == selected).firstOrNull;
  // Guest mode opens only the demo library, a signed-in user never: demo and real data never mix (also while the
  // other mode's list is still loading).
  if (library != null && XDemoData.isDemoId(library.id) != ref.watch(guestModeProvider)) return null;
  return library;
});

/// -- Id of the open library; data providers watch this so they reload when the library changes.
final currentLibraryIdProvider = Provider<String?>((ref) => ref.watch(currentLibraryProvider.select((l) => l?.id)));

/// -- Team members (staff logins) of the open library.
final staffProvider = FutureProvider<List<StaffMemberModel>>((ref) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return const [];
  return ref.watch(libraryRepositoryProvider).fetchStaff(libraryId);
});

final libraryControllerProvider = Provider<LibraryController>(LibraryController.new);

class LibraryController {
  LibraryController(this._ref);

  final Ref _ref;

  LibraryRepository get _repository => _ref.read(libraryRepositoryProvider);

  /// -- New library (1-month free trial); it becomes the open library.
  Future<void> createLibrary({
    required String ownerName,
    required String name,
    required String address,
    String? location,
    double? latitude,
    double? longitude,
  }) async {
    final id = await _repository.createLibrary(
      ownerName: ownerName,
      name: name,
      address: address,
      location: location,
      latitude: latitude,
      longitude: longitude,
    );
    // Keep the setup steps open (shifts) until Finish.
    _ref.read(onboardingProvider.notifier).libraryCreated(id);
    await _ref.read(activeRoleProvider.notifier).openLibrary(id);
    _ref.invalidate(myLibrariesProvider);
    _ref.invalidate(myRolesProvider);
    await Future.wait([_ref.read(myLibrariesProvider.future), _ref.read(myRolesProvider.future)]);
  }

  Future<void> switchLibrary(String libraryId) async {
    await _ref.read(activeRoleProvider.notifier).openLibrary(libraryId);
  }

  Future<void> updateProfile(
    String libraryId, {
    required String name,
    required String address,
    String? location,
    double? latitude,
    double? longitude,
  }) async {
    await _repository.updateLibrary(
      libraryId,
      name: name,
      address: address,
      location: location,
      latitude: latitude,
      longitude: longitude,
    );
    _ref.invalidate(myLibrariesProvider);
  }

  Future<void> updateReminderDays(String libraryId, int days) async {
    await _repository.updateReminderDays(libraryId, days);
    _ref.invalidate(myLibrariesProvider);
  }

  /// Reload after a payment or extension.
  void refreshLibraries() {
    _ref.invalidate(myLibrariesProvider);
    _ref.invalidate(myRolesProvider);
  }

  Future<void> saveStaff({
    String? id,
    required String name,
    required String email,
    required String mobile,
    required Set<StaffPermission> permissions,
  }) async {
    final libraryId = _ref.read(currentLibraryIdProvider)!;
    await _repository.saveStaff(libraryId, id: id, name: name, email: email, mobile: mobile, permissions: permissions);
    _ref.invalidate(staffProvider);
  }

  Future<void> deleteStaff(String id) async {
    await _repository.deleteStaff(id);
    _ref.invalidate(staffProvider);
  }
}
