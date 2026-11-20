import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/members/models/member_model.dart';
import '../../../utils/constants/enums.dart';
import '../../../utils/helpers/helper_function.dart';
import '../supabase_client.dart';

final memberRepositoryProvider = Provider<MemberRepository>(
  (ref) => MemberRepository(ref.watch(supabaseClientProvider)),
);

/// -- Details typed in the Add Member form.
class MemberInput {
  const MemberInput({
    required this.fullName,
    required this.mobile,
    required this.gender,
    this.altMobile,
    this.email,
    this.address,
    this.aadhaar,
    this.notes,
    this.lockerId,
  });

  final String fullName, mobile;
  final Gender gender;
  final String? altMobile, email, address, aadhaar, notes, lockerId;

  Map<String, dynamic> toColumns() {
    String? clean(String? value) => (value ?? '').trim().isEmpty ? null : value!.trim();
    return {
      'full_name': fullName.trim(),
      'mobile': mobile.trim(),
      'gender': gender.value,
      'alt_mobile': clean(altMobile),
      'email': clean(email),
      'address': clean(address),
      'aadhaar': clean(aadhaar)?.replaceAll(' ', ''),
      'notes': clean(notes),
      'locker_id': lockerId,
    };
  }
}

/// -- A plan payment (new admission or renewal). Null fee / dates = the database computes them.
class PlanInput {
  const PlanInput({required this.months, required this.method, this.planLabel, this.fee, this.start, this.end});

  final int months;
  final PaymentMethod method;
  final String? planLabel;
  final double? fee;
  final DateTime? start, end;

  Map<String, dynamic> toParams() => {
    'p_months': months,
    'p_method': method.value,
    'p_plan_label': planLabel,
    'p_fee': fee,
    'p_start': start == null ? null : XHelperFunctions.toDbDate(start!),
    'p_end': end == null ? null : XHelperFunctions.toDbDate(end!),
  };
}

class MemberRepository {
  MemberRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Members of a library (not in the bin).
  Future<List<MemberModel>> fetchMembers(String libraryId) async {
    final rows = await _supabase
        .from('members')
        .select(MemberModel.selectColumns)
        .eq('library_id', libraryId)
        .isFilter('deleted_at', null)
        .order('full_name');
    return rows.map(MemberModel.fromJson).toList();
  }

  Future<MemberModel> fetchMember(String memberId) async {
    final row = await _supabase.from('members').select(MemberModel.selectColumns).eq('id', memberId).single();
    return MemberModel.fromJson(row);
  }

  /// Members in the bin (deleted in the last month).
  Future<List<MemberModel>> fetchDeletedMembers(String libraryId) async {
    final rows = await _supabase
        .from('members')
        .select(MemberModel.selectColumns)
        .eq('library_id', libraryId)
        .not('deleted_at', 'is', null)
        .order('deleted_at', ascending: false);
    return rows.map(MemberModel.fromJson).toList();
  }

  /// Adds a member with one or more shifts (each with an optional seat) and records the first payment.
  Future<String> addMember(
    String libraryId,
    MemberInput member,
    PlanInput plan, {
    required List<({String shiftId, String? seatId})> shifts,
  }) async {
    final columns = member.toColumns();
    return await _supabase.rpc(
      'add_member',
      params: {
        'p_library': libraryId,
        'p_full_name': columns['full_name'],
        'p_mobile': columns['mobile'],
        'p_gender': columns['gender'],
        'p_shifts': [
          for (final s in shifts) {'shift_id': s.shiftId, 'seat_id': s.seatId},
        ],
        'p_alt_mobile': columns['alt_mobile'],
        'p_email': columns['email'],
        'p_address': columns['address'],
        'p_aadhaar': columns['aadhaar'],
        'p_notes': columns['notes'],
        'p_locker': columns['locker_id'],
        ...plan.toParams(),
      },
    ) as String;
  }

  /// Personal details and locker (no payment).
  Future<void> updateMember(String memberId, MemberInput member) async {
    await _supabase.from('members').update(member.toColumns()).eq('id', memberId);
  }

  /// Adds another shift to a member, with its own dates and payment.
  Future<void> addShift(String memberId, {required String shiftId, String? seatId, required PlanInput plan}) async {
    await _supabase.rpc(
      'add_member_shift',
      params: {'p_member': memberId, 'p_shift': shiftId, 'p_seat': seatId, ...plan.toParams()},
    );
  }

  /// Renews some shifts of a member with one payment. Returns shifts that lost their seat (taken meanwhile).
  Future<List<String>> renewShifts(List<String> assignmentIds, PlanInput plan) async {
    final lost = await _supabase.rpc(
      'renew_member_shifts',
      params: {'p_assignments': assignmentIds, ...plan.toParams()},
    );
    return ((lost as List?) ?? const []).cast<String>();
  }

  /// Change the shift and/or seat of one member shift. [seatId] null = Unassigned.
  Future<void> changeShift(String assignmentId, {required String shiftId, String? seatId}) async {
    await _supabase.rpc(
      'change_member_shift',
      params: {'p_assignment': assignmentId, 'p_shift': shiftId, 'p_seat': seatId},
    );
  }

  /// Stops one shift of a member.
  Future<void> removeShift(String assignmentId) async {
    await _supabase.rpc('remove_member_shift', params: {'p_assignment': assignmentId});
  }

  Future<int> unassignExpiredSeats(String libraryId) async {
    return (await _supabase.rpc('unassign_expired_seats', params: {'p_library': libraryId}) as num).toInt();
  }

  Future<void> deleteMember(String memberId) async {
    await _supabase.rpc('delete_member', params: {'p_member': memberId});
  }

  /// Returns false when the member's old seat was taken meanwhile (restored without a seat).
  Future<bool> restoreMember(String memberId) async {
    return await _supabase.rpc('restore_member', params: {'p_member': memberId}) as bool;
  }

  Future<List<PaymentModel>> fetchPayments(String memberId) async {
    final rows = await _supabase.from('payments').select().eq('member_id', memberId).order('paid_at', ascending: false);
    return rows.map(PaymentModel.fromJson).toList();
  }

  Future<List<MemberEventModel>> fetchHistory(String memberId) async {
    final rows = await _supabase
        .from('member_events')
        .select('kind, details, actor_name, created_at, member_id')
        .eq('member_id', memberId)
        .order('created_at', ascending: false);
    return rows.map(MemberEventModel.fromJson).toList();
  }
}
