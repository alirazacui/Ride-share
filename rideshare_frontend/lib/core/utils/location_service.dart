import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Where the phone is. Every method returns null instead of failing, because
/// an SOS must go out even when the position is unknown.
/// Wrapped in a class so tests can replace it.
class LocationService {
  Future<bool> _allowed() async {
    if (!await Geolocator.isLocationServiceEnabled()) return false;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return permission == LocationPermission.always ||
        permission == LocationPermission.whileInUse;
  }

  /// The last position the phone already knows (instant, may be a bit old).
  Future<Position?> lastKnown() async {
    try {
      return await _allowed() ? await Geolocator.getLastKnownPosition() : null;
    } catch (_) {
      return null; // not available in a browser
    }
  }

  /// Roughly where the phone is, to list the rides around it: a kilometre is
  /// close enough, and the server need not know more.
  Future<LatLng?> area() async {
    try {
      if (!await _allowed()) return null;
      Position? p;
      try {
        p = await Geolocator.getLastKnownPosition();
      } catch (_) {
        // not available in a browser
      }
      p ??= await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 15),
        ),
      );
      double round(double v) => (v * 100).round() / 100;
      return LatLng(round(p.latitude), round(p.longitude));
    } catch (_) {
      return null;
    }
  }

  /// Positions while the user shares their location on a live ride. On Android a
  /// notification keeps it running while another app (e.g. Google Maps) is open.
  /// null when location is off or not allowed.
  Future<Stream<Position>?> watch() async {
    try {
      if (!await _allowed()) return null;
      return Geolocator.getPositionStream(
        locationSettings:
            !kIsWeb && defaultTargetPlatform == TargetPlatform.android
            ? AndroidSettings(
                accuracy: LocationAccuracy.high,
                intervalDuration: const Duration(seconds: 5),
                foregroundNotificationConfig:
                    const ForegroundNotificationConfig(
                      notificationTitle: 'Ride Share',
                      notificationText: 'Sharing your location with your ride.',
                      enableWakeLock: true,
                      setOngoing: true,
                    ),
              )
            : const LocationSettings(accuracy: LocationAccuracy.high),
      );
    } catch (_) {
      return null;
    }
  }

  /// A fresh, precise position.
  Future<Position?> current() async {
    try {
      if (!await _allowed()) return null;
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
    } catch (_) {
      return null;
    }
  }
}
