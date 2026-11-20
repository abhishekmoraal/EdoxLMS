import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/members/member_repository.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../library/controllers/library_controller.dart';
import '../../seats/controllers/seat_controller.dart';
import '../models/member_model.dart';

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

/// -- Members in the bin.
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
    _ref.invalidate(deletedMembersProvider);
    _ref.invalidate(assignmentsProvider);
    _ref.invalidate(lockerHoldersProvider);
    _ref.invalidate(dashboardProvider);
    if (memberId != null) {
      _ref.invalidate(memberProvider(memberId));
      _ref.invalidate(memberPaymentsProvider(memberId));
      _ref.invalidate(memberHistoryProvider(memberId));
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

  Future<int> unassignExpiredSeats() async {
    final count = await _repository.unassignExpiredSeats(_libraryId);
    _refresh();
    return count;
  }

  Future<void> deleteMember(String memberId) async {
    await _repository.deleteMember(memberId);
    _refresh(memberId);
  }

  Future<bool> restoreMember(String memberId) async {
    final keptSeat = await _repository.restoreMember(memberId);
    _refresh(memberId);
    return keptSeat;
  }
}
