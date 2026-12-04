import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

/// -- A GPS reading, kept as numbers.
class XGpsPoint {
  const XGpsPoint(this.latitude, this.longitude, {this.accuracyM});

  final double latitude, longitude;

  /// How far off the reading may be, in metres (null when unknown, e.g. saved earlier).
  final double? accuracyM;

  /// Readings worse than this are kept but flagged (QR attendance refuses scans worse than 100 m too).
  static const goodAccuracyM = 100.0;

  /// Latitude −90 to 90 and longitude −180 to 180, both real numbers.
  bool get isValid => latitude.isFinite && longitude.isFinite && latitude.abs() <= 90 && longitude.abs() <= 180;

  bool get isAccurate => accuracyM == null || accuracyM! <= goodAccuracyM;

  /// "26.912400"
  static String format(double value) => value.toStringAsFixed(6);

  Map<String, dynamic> toJson() => {'lat': latitude, 'lng': longitude, 'acc': accuracyM};

  static XGpsPoint? fromJson(Object? json) {
    if (json is! Map) return null;
    // Only real numbers are accepted (a saved draft could be old or edited).
    final lat = json['lat'], lng = json['lng'], acc = json['acc'];
    if (lat is! num || lng is! num) return null;
    final point = XGpsPoint(lat.toDouble(), lng.toDouble(), accuracyM: acc is num ? acc.toDouble() : null);
    return point.isValid ? point : null;
  }

  @override
  bool operator ==(Object other) =>
      other is XGpsPoint && other.latitude == latitude && other.longitude == longitude && other.accuracyM == accuracyM;

  @override
  int get hashCode => Object.hash(latitude, longitude, accuracyM);
}

/// -- Why the location could not be read.
enum XLocationProblem { serviceOff, denied, deniedForever, timeout, unavailable }

class XLocationException implements Exception {
  const XLocationException(this.problem);

  final XLocationProblem problem;

  /// A clear message for each case (the browser words differ from the phone's).
  String get message => switch (problem) {
    XLocationProblem.serviceOff =>
      kIsWeb
          ? 'Location is turned off on this computer. Turn it on and tap Retry.'
          : 'Location (GPS) is turned off. Turn it on and tap Retry.',
    XLocationProblem.denied =>
      kIsWeb
          ? 'Location was not allowed. Tap Retry and choose Allow when the browser asks.'
          : 'Location permission was not given. Tap Retry and choose Allow.',
    XLocationProblem.deniedForever =>
      kIsWeb
          ? 'Location is blocked for this site. Allow it from the lock icon in the address bar, then tap Retry.'
          : 'Location permission is blocked. Open settings, allow Location for EDOX Library, then tap Retry.',
    XLocationProblem.timeout => 'Could not get your location in time. Move near a window or outside and tap Retry.',
    XLocationProblem.unavailable => 'Could not get your location. Please tap Retry.',
  };

  @override
  String toString() => message;
}

/// -- Reads the device location ("Use current location"). Overridden in tests.
final locationReaderProvider = Provider<Future<XGpsPoint> Function()>((ref) => XLocationHelper.current);

class XLocationHelper {
  XLocationHelper._();

  /// How long to wait for a fix before giving up (a cold GPS can take a while indoors).
  static const timeout = Duration(seconds: 30);

  /// The current position, asking for permission first. Throws [XLocationException] with the reason.
  static Future<XGpsPoint> current() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) throw const XLocationException(XLocationProblem.serviceOff);
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) throw const XLocationException(XLocationProblem.denied);
      if (permission == LocationPermission.deniedForever) {
        throw const XLocationException(XLocationProblem.deniedForever);
      }
      final Position position;
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, timeLimit: timeout),
        );
      } on TimeoutException {
        // Phones may still know a recent fix.
        final last = kIsWeb ? null : await Geolocator.getLastKnownPosition();
        if (last == null) throw const XLocationException(XLocationProblem.timeout);
        return _point(last);
      }
      return _point(position);
    } on XLocationException {
      rethrow;
    } on LocationServiceDisabledException {
      throw const XLocationException(XLocationProblem.serviceOff);
    } on PermissionDeniedException {
      throw const XLocationException(XLocationProblem.denied);
    } on TimeoutException {
      throw const XLocationException(XLocationProblem.timeout);
    } catch (_) {
      throw const XLocationException(XLocationProblem.unavailable);
    }
  }

  static XGpsPoint _point(Position p) {
    final point = XGpsPoint(p.latitude, p.longitude, accuracyM: p.accuracy);
    if (!point.isValid) throw const XLocationException(XLocationProblem.unavailable);
    return point;
  }

  /// Phone settings of the app (permission blocked) or the location settings (GPS off). Not available on the web.
  static Future<void> openAppSettings() => Geolocator.openAppSettings();

  static Future<void> openLocationSettings() => Geolocator.openLocationSettings();
}
