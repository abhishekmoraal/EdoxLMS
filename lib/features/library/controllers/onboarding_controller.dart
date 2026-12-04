import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../utils/device/location_helper.dart';
import '../../../utils/local_storage/storage_utility.dart';
import '../../authentication/controllers/auth_controller.dart';

/// -- Everything typed during library setup. Kept for the whole flow (not tied to the screen), so Back, Next, the
/// system / browser back button and the location permission popup never clear it.
class OnboardingDraft {
  const OnboardingDraft({
    this.ownerName = '',
    this.libraryName = '',
    this.address = '',
    this.location = '',
    this.point,
    this.step = 0,
    this.libraryId,
  });

  final String ownerName, libraryName, address, location;

  /// The library's GPS point ("Use current location").
  final XGpsPoint? point;

  /// 0 = library details, 1 = shifts.
  final int step;

  /// Set once step 1 created the library (its free trial has started); Back then edits it instead.
  final String? libraryId;

  static const empty = OnboardingDraft();

  OnboardingDraft copyWith({
    String? ownerName,
    String? libraryName,
    String? address,
    String? location,
    XGpsPoint? point,
    int? step,
    String? libraryId,
  }) => OnboardingDraft(
    ownerName: ownerName ?? this.ownerName,
    libraryName: libraryName ?? this.libraryName,
    address: address ?? this.address,
    location: location ?? this.location,
    point: point ?? this.point,
    step: step ?? this.step,
    libraryId: libraryId ?? this.libraryId,
  );

  Map<String, dynamic> toJson() => {
    'owner': ownerName,
    'name': libraryName,
    'address': address,
    'location': location,
    'point': point?.toJson(),
  };

  factory OnboardingDraft.fromJson(Map<String, dynamic> json) => OnboardingDraft(
    ownerName: json['owner'] as String? ?? '',
    libraryName: json['name'] as String? ?? '',
    address: json['address'] as String? ?? '',
    location: json['location'] as String? ?? '',
    point: XGpsPoint.fromJson(json['point']),
  );
}

/// -- The setup in progress. A draft of step 1 is also saved on this device (per account), so closing the app or
/// refreshing the page keeps it; it is cleared once the library is created.
final onboardingProvider = NotifierProvider<OnboardingController, OnboardingDraft>(OnboardingController.new);

/// -- The library being set up, while the Shifts step is open (the router keeps the user on setup until Finish).
final onboardingLibraryProvider = Provider<String?>((ref) => ref.watch(onboardingProvider).libraryId);

class OnboardingController extends Notifier<OnboardingDraft> {
  static const storageKey = 'onboarding_draft';

  String? get _userId => ref.read(currentUserIdProvider);

  @override
  OnboardingDraft build() {
    final userId = ref.watch(currentUserIdProvider);
    if (userId == null) return OnboardingDraft.empty;
    try {
      final saved = ref.read(localStorageProvider).getString(storageKey);
      if (saved == null) return OnboardingDraft.empty;
      final json = jsonDecode(saved) as Map<String, dynamic>;
      // A draft of another account on this device is ignored.
      if (json['user'] != userId) return OnboardingDraft.empty;
      return OnboardingDraft.fromJson((json['draft'] as Map).cast<String, dynamic>());
    } catch (_) {
      return OnboardingDraft.empty;
    }
  }

  /// Every change is kept at once.
  void update({String? ownerName, String? libraryName, String? address, String? location}) {
    state = state.copyWith(ownerName: ownerName, libraryName: libraryName, address: address, location: location);
    _save();
  }

  void setPoint(XGpsPoint point) {
    if (!point.isValid) return;
    state = state.copyWith(point: point);
    _save();
  }

  /// Step 1 saved: the library exists; show the shifts. The device draft is no longer needed.
  void libraryCreated(String libraryId) {
    state = state.copyWith(libraryId: libraryId, step: 1);
    _clearStorage();
  }

  void showShifts() => state = state.copyWith(step: 1);

  void backToDetails() => state = state.copyWith(step: 0);

  /// Finish (or sign out): forget everything.
  void finish() {
    state = OnboardingDraft.empty;
    _clearStorage();
  }

  void _save() {
    if (state.libraryId != null || _userId == null) return;
    try {
      ref.read(localStorageProvider).setString(storageKey, jsonEncode({'user': _userId, 'draft': state.toJson()}));
    } catch (_) {
      // Only a convenience.
    }
  }

  void _clearStorage() {
    try {
      ref.read(localStorageProvider).remove(storageKey);
    } catch (_) {}
  }
}
