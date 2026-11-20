import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/library/library_repository.dart';
import '../../../utils/constants/enums.dart';
import '../../../utils/local_storage/storage_utility.dart';
import '../../authentication/controllers/auth_controller.dart';
import '../models/library_model.dart';
import '../models/staff_member_model.dart';

/// -- Libraries the signed-in user owns or works at.
final myLibrariesProvider = FutureProvider<List<LibraryModel>>((ref) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null || ref.watch(appModeProvider) == LoginRole.administration) return const [];
  return ref.watch(libraryRepositoryProvider).fetchMyLibraries();
});

/// -- The library picked in the library switcher (remembered on this device).
final selectedLibraryIdProvider = NotifierProvider<SelectedLibraryController, String?>(SelectedLibraryController.new);

class SelectedLibraryController extends Notifier<String?> {
  static const _storageKey = 'selected_library_id';

  @override
  String? build() => ref.watch(localStorageProvider).getString(_storageKey);

  Future<void> select(String libraryId) async {
    state = libraryId;
    await ref.read(localStorageProvider).setString(_storageKey, libraryId);
  }
}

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
  final libraries = ref.watch(myLibrariesProvider).value ?? const [];
  if (libraries.isEmpty) return null;
  final selected = ref.watch(selectedLibraryIdProvider);
  return libraries.firstWhere((library) => library.id == selected, orElse: () => libraries.first);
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
  }) async {
    final id = await _repository.createLibrary(ownerName: ownerName, name: name, address: address, location: location);
    await _ref.read(selectedLibraryIdProvider.notifier).select(id);
    _ref.invalidate(myLibrariesProvider);
    await _ref.read(myLibrariesProvider.future);
  }

  Future<void> switchLibrary(String libraryId) async {
    await _ref.read(selectedLibraryIdProvider.notifier).select(libraryId);
  }

  Future<void> updateProfile(
    String libraryId, {
    required String name,
    required String address,
    String? location,
  }) async {
    await _repository.updateLibrary(libraryId, name: name, address: address, location: location);
    _ref.invalidate(myLibrariesProvider);
  }

  Future<void> updateReminderDays(String libraryId, int days) async {
    await _repository.updateReminderDays(libraryId, days);
    _ref.invalidate(myLibrariesProvider);
  }

  /// Reload after a payment or extension.
  void refreshLibraries() => _ref.invalidate(myLibrariesProvider);

  Future<void> saveStaff({
    String? id,
    required String name,
    required String mobile,
    required Set<StaffPermission> permissions,
  }) async {
    final libraryId = _ref.read(currentLibraryIdProvider)!;
    await _repository.saveStaff(libraryId, id: id, name: name, mobile: mobile, permissions: permissions);
    _ref.invalidate(staffProvider);
  }

  Future<void> deleteStaff(String id) async {
    await _repository.deleteStaff(id);
    _ref.invalidate(staffProvider);
  }
}
