import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/seats/models/seat_models.dart';
import '../guest/guest_mode.dart';

final seatRepositoryProvider = Provider<SeatRepository>((ref) => SeatRepository(ref.watch(dataClientProvider)));

/// -- Shifts, seats, seat assignments and lockers.
class SeatRepository {
  SeatRepository(this._supabase);

  final SupabaseClient _supabase;

  /* ---------------------------- Shifts ---------------------------------*/

  /// All 7 shift types of a library (on and off).
  Future<List<ShiftModel>> fetchShifts(String libraryId) async {
    final rows = await _supabase.from('shifts').select().eq('library_id', libraryId);
    final shifts = rows.map(ShiftModel.fromJson).toList()..sort((a, b) => a.type.index.compareTo(b.type.index));
    return shifts;
  }

  /// Saves names, timings and fees of several shifts at once; the database checks the timings after all of them.
  Future<void> saveShifts(String libraryId, List<ShiftModel> shifts) async {
    await _supabase.rpc(
      'save_shifts',
      params: {'p_library': libraryId, 'p_shifts': shifts.map((s) => s.toSaveJson()).toList()},
    );
  }

  /// Turning a shift off releases its members' seats. Returns how many seats were released.
  Future<int> setShiftEnabled(String shiftId, bool enabled) async {
    final released = await _supabase.rpc('set_shift_enabled', params: {'p_shift': shiftId, 'p_enabled': enabled});
    return (released as num).toInt();
  }

  /* ---------------------------- Seats ---------------------------------*/

  Future<List<SeatModel>> fetchSeats(String libraryId) async {
    final rows = await _supabase
        .from('seats')
        .select()
        .eq('library_id', libraryId)
        .isFilter('deleted_at', null)
        .order('series', ascending: true)
        .order('number', ascending: true);
    return rows.map(SeatModel.fromJson).toList();
  }

  Future<List<SeatModel>> fetchDeletedSeats(String libraryId) async {
    final rows = await _supabase
        .from('seats')
        .select()
        .eq('library_id', libraryId)
        .not('deleted_at', 'is', null)
        .order('deleted_at', ascending: false);
    return rows.map(SeatModel.fromJson).toList();
  }

  /// Every shift of every member (not in the bin): who holds which seat in which shift, and when.
  Future<List<SeatAssignment>> fetchAssignments(String libraryId) async {
    final rows = await _supabase
        .from('member_shifts')
        .select(
          'id, member_id, shift_id, seat_id, start_date, end_date, member:members!inner(full_name, mobile, deleted_at)',
        )
        .eq('library_id', libraryId)
        .isFilter('member.deleted_at', null);
    return rows.map(SeatAssignment.fromJson).toList();
  }

  /// Adds seats [from]..[to] to a group (A 1..10 -> A1..A10, Boys 1..50 -> Boys-1..Boys-50). Seats that already
  /// exist are refused by the server (SEATS_EXIST). Returns how many were added.
  Future<int> addSeats(String libraryId, String series, int from, int to) async {
    final added = await _supabase.rpc(
      'add_seats',
      params: {'p_library': libraryId, 'p_series': series, 'p_from': from, 'p_to': to},
    );
    return (added as num).toInt();
  }

  /// Renames a seat group (Boys -> Boy): every label follows. Returns how many seats were renamed.
  Future<int> renameSeatGroup(String libraryId, String oldName, String newName) async {
    final renamed = await _supabase.rpc(
      'rename_seat_group',
      params: {'p_library': libraryId, 'p_old': oldName, 'p_new': newName},
    );
    return (renamed as num).toInt();
  }

  /// Moves every seat of a group to the Bin; students on them are unassigned.
  Future<({int seats, int unassigned})> deleteSeatGroup(String libraryId, String name) async {
    final result = await _supabase.rpc('delete_seat_group', params: {'p_library': libraryId, 'p_series': name}) as Map;
    return (seats: (result['seats'] as num).toInt(), unassigned: (result['unassigned'] as num).toInt());
  }

  Future<void> setMaintenance(String seatId, bool underMaintenance) async {
    await _supabase.from('seats').update({'under_maintenance': underMaintenance}).eq('id', seatId);
  }

  /// Returns how many member shifts lost the seat.
  Future<int> deleteSeat(String seatId) async {
    return (await _supabase.rpc('delete_seat', params: {'p_seat': seatId}) as num).toInt();
  }

  Future<void> restoreSeat(String seatId) async {
    await _supabase.rpc('restore_seat', params: {'p_seat': seatId});
  }

  /* ---------------------------- Lockers ---------------------------------*/

  Future<List<LockerModel>> fetchLockers(String libraryId) async {
    final rows = await _supabase.from('lockers').select().eq('library_id', libraryId).order('label', ascending: true);
    return rows.map(LockerModel.fromJson).toList();
  }

  /// Locker id -> member name, for lockers that are in use.
  /// Locker id → the member who has it (name, mobile, since when).
  Future<Map<String, LockerHolder>> fetchLockerHolders(String libraryId) async {
    final rows = await _supabase
        .from('members')
        .select('id, locker_id, full_name, mobile, locker_assigned_at')
        .eq('library_id', libraryId)
        .isFilter('deleted_at', null)
        .not('locker_id', 'is', null);
    return {for (final row in rows) row['locker_id'] as String: LockerHolder.fromJson(row)};
  }

  Future<void> addLocker(String libraryId, String label) async {
    await _supabase.from('lockers').insert({'library_id': libraryId, 'label': label.trim()});
  }

  Future<void> deleteLocker(String id) async {
    await _supabase.from('lockers').delete().eq('id', id);
  }
}
