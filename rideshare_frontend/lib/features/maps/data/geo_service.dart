import 'package:dio/dio.dart';
import 'package:latlong2/latlong.dart';

/// A place found by search or by tapping the map.
class Place {
  const Place({
    required this.name,
    required this.address,
    required this.position,
  });

  /// Short name shown on the stop chip, e.g. "Kalma Chowk".
  final String name;

  /// Longer description, e.g. "Kalma Chowk, Gulberg, Lahore".
  final String address;
  final LatLng position;
}

/// Road route between stops (from OSRM).
class RoadRoute {
  const RoadRoute({
    required this.points,
    required this.distanceKm,
    required this.durationMinutes,
  });

  final List<LatLng> points;
  final double distanceKm;
  final int durationMinutes;
}

/// Free OpenStreetMap services (no API key):
///  * Nominatim — place search and "what is at this point" (reverse geocoding)
///  * OSRM demo server — driving route between stops
///
/// Both ask for light use (about 1 request/second); the screens debounce calls.
class GeoService {
  GeoService([Dio? dio])
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 15),
              // Nominatim requires an identifying User-Agent.
              headers: {'User-Agent': 'RideShareFYP/1.0 (university project)'},
            ),
          );

  final Dio _dio;
  static const _nominatim = 'https://nominatim.openstreetmap.org';

  /// Nominatim allows about one request per second: calls wait their turn.
  static const _nominatimGap = Duration(milliseconds: 1100);
  Future<void> _nominatimQueue = Future.value();
  DateTime _lastNominatim = DateTime.fromMillisecondsSinceEpoch(0);

  Future<T> _throttled<T>(Future<T> Function() call) {
    final result = _nominatimQueue.then((_) async {
      final wait = _nominatimGap - DateTime.now().difference(_lastNominatim);
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      _lastNominatim = DateTime.now();
      return call();
    });
    _nominatimQueue = result.then((_) {}, onError: (_) {});
    return result;
  }

  static const _osrm = 'https://router.project-osrm.org';

  /// Search places in Pakistan by text.
  Future<List<Place>> search(String query) async {
    if (query.trim().length < 3) return const [];
    final response = await _throttled(
      () => _dio.get<List<dynamic>>(
        '$_nominatim/search',
        queryParameters: {
          'accept-language': 'en',
          'q': query,
          'format': 'jsonv2',
          'countrycodes': 'pk',
          'addressdetails': 1,
          'limit': 6,
        },
      ),
    );
    return [
      for (final item in response.data ?? const [])
        _placeFromJson(item as Map<String, dynamic>),
    ];
  }

  /// Name of the place at a point (falls back to coordinates if unknown).
  Future<Place> reverse(LatLng point) async {
    try {
      final response = await _throttled(
        () => _dio.get<Map<String, dynamic>>(
          '$_nominatim/reverse',
          queryParameters: {
            'accept-language': 'en',
            'lat': point.latitude,
            'lon': point.longitude,
            'format': 'jsonv2',
            'zoom': 17,
            'addressdetails': 1,
          },
        ),
      );
      final data = response.data;
      if (data != null && data['error'] == null) {
        final place = _placeFromJson(data);
        return Place(name: place.name, address: place.address, position: point);
      }
    } on DioException {
      // Offline or rate-limited: keep the stop, the driver can rename it.
    }
    return Place(
      name:
          '${point.latitude.toStringAsFixed(4)}, ${point.longitude.toStringAsFixed(4)}',
      address: '',
      position: point,
    );
  }

  /// Driving route through all points, or null if routing is unavailable.
  Future<RoadRoute?> route(List<LatLng> points) async {
    if (points.length < 2) return null;
    final coords = points.map((p) => '${p.longitude},${p.latitude}').join(';');
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '$_osrm/route/v1/driving/$coords',
        queryParameters: {'overview': 'full', 'geometries': 'geojson'},
      );
      final routes = response.data?['routes'] as List?;
      if (routes == null || routes.isEmpty) return null;
      final best = routes.first as Map<String, dynamic>;
      final line =
          (best['geometry'] as Map<String, dynamic>)['coordinates'] as List;
      return RoadRoute(
        points: [
          for (final c in line)
            LatLng(
              ((c as List)[1] as num).toDouble(),
              (c[0] as num).toDouble(),
            ),
        ],
        distanceKm: (best['distance'] as num) / 1000,
        durationMinutes: ((best['duration'] as num) / 60).ceil(),
      );
    } on DioException {
      return null;
    }
  }

  static Place _placeFromJson(Map<String, dynamic> json) {
    final address =
        (json['address'] as Map?)?.cast<String, dynamic>() ?? const {};
    String? pick(List<String> keys) {
      for (final key in keys) {
        final value = address[key];
        if (value is String && value.isNotEmpty) return value;
      }
      return null;
    }

    final rawName = json['name'];
    final name = (rawName is String && rawName.isNotEmpty)
        ? rawName
        : pick([
                'road',
                'neighbourhood',
                'suburb',
                'village',
                'town',
                'city',
              ]) ??
              (json['display_name'] as String? ?? 'Selected point')
                  .split(',')
                  .first;
    final area = pick(['suburb', 'neighbourhood', 'quarter', 'city_district']);
    final city = pick(['city', 'town', 'village', 'county']);
    final details = [if (area != null && area != name) area, ?city].join(', ');

    return Place(
      name: name,
      address: details.isEmpty
          ? (json['display_name'] as String? ?? '')
          : '$name, $details',
      position: LatLng(
        double.parse('${json['lat']}'),
        double.parse('${json['lon']}'),
      ),
    );
  }
}
