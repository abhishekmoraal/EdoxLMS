import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/members/member_repository.dart';
import '../../biometric/controllers/biometric_controller.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../library/controllers/library_controller.dart';
import '../../seats/controllers/seat_controller.dart';
import '../models/member_model.dart';
import 'invoice_controller.dart';

/// -- Members of the open library.
final membersProvider = FutureProvider<List<MemberModel>>((ref) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return const [];
  return ref.watch(memberRepositoryProvider).fetchMembers(libraryId);
});

final memberProvider = FutureProvider.family<MemberModel, String>(
  (ref, memberId) => ref.watch(memberRepositoryProvider).fetchMember(memberId),
);

final memberPaymentsProvider = FutureProvider.family<List<PaymentModel>, String>(
  (ref, memberId) => ref.watch(memberRepositoryProvider).fetchPayments(memberId),
);

final memberHistoryProvider = FutureProvider.family<List<MemberEventModel>, String>(
  (ref, memberId) => ref.watch(memberRepositoryProvider).fetchHistory(memberId),
);

/// -- Members in the Bin (restorable for a month).
final deletedMembersProvider = FutureProvider<List<MemberModel>>((ref) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return const [];
  return ref.watch(memberRepositoryProvider).fetchDeletedMembers(libraryId);
});

final memberControllerProvider = Provider<MemberController>(MemberController.new);

class MemberController {
  MemberController(this._ref);

  final Ref _ref;

  MemberRepository get _repository => _ref.read(memberRepositoryProvider);
  String get _libraryId => _ref.read(currentLibraryIdProvider)!;

  /// Everything that shows members, seats or money.
  void _refresh([String? memberId]) {
    _ref.invalidate(membersProvider);
    _ref.invalidate(assignmentsProvider);
    _ref.invalidate(lockerHoldersProvider);
    _ref.invalidate(dashboardProvider);
    if (memberId != null) {
      _ref.invalidate(memberProvider(memberId));
      _ref.invalidate(memberPaymentsProvider(memberId));
      _ref.invalidate(memberHistoryProvider(memberId));
      _ref.invalidate(memberInvoicesProvider(memberId));
      // A payment or renewal moves the member's access on the biometric machine.
      _ref.invalidate(memberBiometricProvider(memberId));
    }
  }

  Future<String> addMember(
    MemberInput member,
    PlanInput plan, {
    required List<({String shiftId, String? seatId})> shifts,
  }) async {
    final id = await _repository.addMember(_libraryId, member, plan, shifts: shifts);
    _refresh(id);
    return id;
  }

  Future<void> updateMember(String memberId, MemberInput member) async {
    await _repository.updateMember(memberId, member);
    _refresh(memberId);
  }

  Future<void> addShift(String memberId, {required String shiftId, String? seatId, required PlanInput plan}) async {
    await _repository.addShift(memberId, shiftId: shiftId, seatId: seatId, plan: plan);
    _refresh(memberId);
  }

  /// Returns the shifts that lost their seat because it was taken meanwhile.
  Future<List<String>> renewShifts(String memberId, List<String> assignmentIds, PlanInput plan) async {
    final lost = await _repository.renewShifts(assignmentIds, plan);
    _refresh(memberId);
    return lost;
  }

  Future<void> changeShift(String memberId, String assignmentId, {required String shiftId, String? seatId}) async {
    await _repository.changeShift(assignmentId, shiftId: shiftId, seatId: seatId);
    _refresh(memberId);
  }

  Future<void> removeShift(String memberId, String assignmentId) async {
    await _repository.removeShift(assignmentId);
    _refresh(memberId);
  }

  /// Moves a member to the Bin. The seat and locker are freed.
  Future<({int seatsFreed, bool lockerFreed})> deleteMember(String memberId) async {
    final result = await _repository.deleteMember(memberId);
    _refresh(memberId);
    _ref.invalidate(deletedMembersProvider);
    _ref.invalidate(lockersProvider);
    return result;
  }

  Future<MemberRestoreResult> restoreMember(String memberId) async {
    final result = await _repository.restoreMember(memberId);
    _refresh(memberId);
    _ref.invalidate(deletedMembersProvider);
    _ref.invalidate(lockersProvider);
    return result;
  }

  Future<int> unassignExpiredSeats() async {
    final count = await _repository.unassignExpiredSeats(_libraryId);
    _refresh();
    return count;
  }
}
