import 'package:geolocator/geolocator.dart';

import '../../../core/network/api_client.dart';
import 'live_ride.dart';

class LiveRepository {
  LiveRepository(this._api);

  final ApiClient _api;

  Future<(LiveRide, LiveRoute)> open(int tripId) async {
    final json = await _api.get('/rides/live/$tripId/');
    return (
      LiveRide.fromJson(json),
      LiveRoute.fromJson(json['route'] as Map<String, dynamic>),
    );
  }

  /// The others' positions, without sending ours.
  Future<LiveRide> look(int tripId) async => LiveRide.fromJson(
    await _api.get('/rides/live/$tripId/', query: {'route': '0'}),
  );

  /// Send our position and get the others' back.
  Future<LiveRide> send(int tripId, Position p) async => LiveRide.fromJson(
    await _api.post(
      '/rides/live/$tripId/location/',
      data: {
        'latitude': p.latitude.toStringAsFixed(6),
        'longitude': p.longitude.toStringAsFixed(6),
        'accuracy_m': p.accuracy.round().clamp(0, 1000000),
        // Phones report 0 or -1 while standing still: then it is unknown.
        if (p.speed > 1 && p.heading >= 0 && p.heading <= 360)
          'heading': p.heading.round(),
        if (p.speed >= 0) 'speed_kmh': (p.speed * 3.6).round().clamp(0, 400),
      },
    ),
  );

  /// The link for this user's family; null when there is none.
  Future<String?> familyLink(int tripId) async =>
      (await _api.get('/rides/live/$tripId/family-link/'))['url'] as String?;

  Future<String?> createFamilyLink(int tripId) async =>
      (await _api.post('/rides/live/$tripId/family-link/'))['url'] as String?;

  Future<void> stopFamilyLink(int tripId) =>
      _api.delete('/rides/live/$tripId/family-link/');

  Future<void> stopSharing(int tripId) =>
      _api.post('/rides/live/$tripId/stop-sharing/');
}
