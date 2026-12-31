import 'package:latlong2/latlong.dart';

import '../../../core/network/api_client.dart';

/// The backend keeps 6 decimals.
String _degrees(double value) => value.toStringAsFixed(6);

LatLng _point(Map<String, dynamic> json, String prefix) => LatLng(
  double.parse('${json['${prefix}latitude']}'),
  double.parse('${json['${prefix}longitude']}'),
);

/// A journey the user makes often. New rides along it are notified.
class SavedRoute {
  const SavedRoute({
    this.id,
    required this.name,
    required this.fromName,
    required this.from,
    required this.toName,
    required this.to,
    this.hour,
    this.minute = 0,
    this.days = const {},
    this.alerts = true,
  });

  final int? id;
  final String name;
  final String fromName;
  final LatLng from;
  final String toName;
  final LatLng to;

  /// Null: any time of the day.
  final int? hour;
  final int minute;

  /// 0 = Monday. Empty: every day.
  final Set<int> days;
  final bool alerts;

  factory SavedRoute.fromJson(Map<String, dynamic> json) {
    final time = (json['leave_at'] as String?)?.split(':');
    return SavedRoute(
      id: json['id'] as int,
      name: json['name'] as String,
      fromName: json['from_name'] as String,
      from: _point(json, 'from_'),
      toName: json['to_name'] as String,
      to: _point(json, 'to_'),
      hour: time == null ? null : int.parse(time[0]),
      minute: time == null ? 0 : int.parse(time[1]),
      days: {...(json['days'] as List? ?? []).cast<int>()},
      alerts: json['alerts'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'from_name': fromName,
    'from_latitude': _degrees(from.latitude),
    'from_longitude': _degrees(from.longitude),
    'to_name': toName,
    'to_latitude': _degrees(to.latitude),
    'to_longitude': _degrees(to.longitude),
    'leave_at': hour == null
        ? null
        : '${'$hour'.padLeft(2, '0')}:${'$minute'.padLeft(2, '0')}',
    'days': days.toList()..sort(),
    'alerts': alerts,
  };
}

/// Home, university: the emergency contact hears when a ride arrives here.
class SafePlace {
  const SafePlace({
    this.id,
    required this.name,
    required this.address,
    required this.position,
  });

  final int? id;
  final String name;
  final String address;
  final LatLng position;

  factory SafePlace.fromJson(Map<String, dynamic> json) => SafePlace(
    id: json['id'] as int,
    name: json['name'] as String,
    address: json['address'] as String? ?? '',
    position: _point(json, ''),
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'address': address,
    'latitude': _degrees(position.latitude),
    'longitude': _degrees(position.longitude),
  };
}

class SavedRepository {
  SavedRepository(this._api);

  final ApiClient _api;

  Future<List<SavedRoute>> routes() async => [
    for (final r in (await _api.get('/saved-routes/'))['results'] as List)
      SavedRoute.fromJson(r as Map<String, dynamic>),
  ];

  Future<void> saveRoute(SavedRoute route) => route.id == null
      ? _api.post('/saved-routes/', data: route.toJson())
      : _api.patch('/saved-routes/${route.id}/', data: route.toJson());

  Future<void> setAlerts(int id, bool on) =>
      _api.patch('/saved-routes/$id/', data: {'alerts': on});

  Future<void> deleteRoute(int id) => _api.delete('/saved-routes/$id/');

  Future<List<SafePlace>> places() async => [
    for (final p in (await _api.get('/safe-places/'))['results'] as List)
      SafePlace.fromJson(p as Map<String, dynamic>),
  ];

  Future<void> addPlace(SafePlace place) =>
      _api.post('/safe-places/', data: place.toJson());

  Future<void> deletePlace(int id) => _api.delete('/safe-places/$id/');
}
