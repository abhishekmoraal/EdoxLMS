import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/biometric/biometric_repository.dart';
import '../../library/controllers/library_controller.dart';
import '../models/biometric_device_model.dart';

/// -- Administration allows biometric setup (when off, the Biometric tab is hidden for every library).
final biometricAllowedProvider = FutureProvider<bool>(
  (ref) => ref.watch(biometricRepositoryProvider).fetchSetupAllowed(),
);

/// -- The open library's machine (owner only), or null before the first save.
final biometricDeviceProvider = FutureProvider<BiometricDeviceModel?>((ref) async {
  final library = ref.watch(currentLibraryProvider);
  if (library == null || !library.isOwner) return null;
  return ref.watch(biometricRepositoryProvider).fetchDevice(library.id);
});

/// -- A member's link to the machine.
final memberBiometricProvider = FutureProvider.family<MemberBiometric, String>(
  (ref, memberId) => ref.watch(biometricRepositoryProvider).fetchMember(memberId),
);

/// -- Administration: one library's machine (read-only).
final adminBiometricDeviceProvider = FutureProvider.family<BiometricDeviceModel?, String>(
  (ref, libraryId) => ref.watch(biometricRepositoryProvider).fetchDevice(libraryId),
);

/// -- Administration: every library with its machine.
final adminBiometricListProvider = FutureProvider<List<AdminBiometricRow>>(
  (ref) => ref.watch(biometricRepositoryProvider).fetchAll(),
);

final biometricControllerProvider = Provider<BiometricController>(BiometricController.new);

class BiometricController {
  BiometricController(this._ref);

  final Ref _ref;

  BiometricRepository get _repository => _ref.read(biometricRepositoryProvider);
  String get _libraryId => _ref.read(currentLibraryIdProvider)!;

  Future<BiometricDeviceModel> save(BiometricInput input) async {
    final device = await _repository.saveDevice(_libraryId, input);
    _ref.invalidate(biometricDeviceProvider);
    _ref.invalidate(memberBiometricProvider);
    return device;
  }

  Future<int> assignIds() async {
    final n = await _repository.assignIds(_libraryId);
    _ref.invalidate(biometricDeviceProvider);
    _ref.invalidate(memberBiometricProvider);
    return n;
  }

  Future<int> resync() async {
    final n = await _repository.resync(_libraryId);
    _ref.invalidate(biometricDeviceProvider);
    _ref.invalidate(memberBiometricProvider);
    return n;
  }

  Future<MemberBiometric> setMemberId(String memberId, String? id) async {
    final result = await _repository.setMemberId(memberId, id);
    _ref.invalidate(memberBiometricProvider(memberId));
    _ref.invalidate(biometricDeviceProvider);
    return result;
  }
}
