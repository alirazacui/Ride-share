import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../core/network/api_exception.dart';
import '../../core/utils/location_service.dart';
import 'data/live_repository.dart';
import 'data/live_ride.dart';

/// Follows one live ride for the whole app. It starts when the live map is
/// opened and keeps sharing after the map is closed, until the ride ends, the
/// user turns sharing off, or logs out.
class LiveTracker extends ChangeNotifier {
  LiveTracker(this._repository, this._location);

  static const interval = Duration(seconds: 5);

  final LiveRepository _repository;
  LiveRepository get repository => _repository;
  final LocationService _location;

  int? _tripId;
  LiveRide? _ride;
  LiveRoute? _route;
  Position? _me;
  DateTime? _meAt;
  String? _error;
  bool _ended = false;
  bool _wantsToShare = true;
  bool _locationOff = false;
  bool _busy = false;
  bool _watched = false;
  StreamSubscription<Position>? _positions;
  Timer? _timer;

  int? get tripId => _tripId;
  LiveRide? get ride => _ride;
  LiveRoute? get route => _route;
  LatLng? get me => _me == null ? null : LatLng(_me!.latitude, _me!.longitude);
  String? get error => _error;
  bool get ended => _ended;

  /// Location is turned off, or the user did not allow it.
  bool get locationOff => _locationOff;
  bool get isSharing => _tripId != null && _positions != null;

  /// The map is on screen: keep positions of the others coming.
  set watched(bool value) => _watched = value;

  Future<void> follow(int tripId) async {
    if (_tripId == tripId && !_ended) return refresh();
    _reset();
    _tripId = tripId;
    notifyListeners();
    _timer = Timer.periodic(interval, (_) => refresh());
    await refresh();
    if (_tripId == tripId && !_ended) await share();
  }

  Future<void> share() async {
    _wantsToShare = true;
    if (_positions != null || _tripId == null) return;
    final trip = _tripId;
    final stream = await _location.watch();
    if (_tripId != trip || _positions != null || !_wantsToShare) return;
    _locationOff = stream == null;
    _positions = stream?.listen(
      (p) {
        final first = _me == null;
        _me = p;
        _meAt = DateTime.now();
        notifyListeners();
        if (first) refresh();
      },
      onError: (_) {
        // GPS was switched off during the ride.
        _positions?.cancel();
        _positions = null;
        _locationOff = true;
        notifyListeners();
      },
    );
    notifyListeners();
  }

  Future<void> stopSharing() async {
    _wantsToShare = false;
    _positions?.cancel().ignore(); // do not wait: tell the server at once
    _positions = null;
    _me = null;
    notifyListeners();
    final trip = _tripId;
    if (trip == null) return;
    try {
      await _repository.stopSharing(trip);
    } on ApiException catch (_) {
      // Offline: the position simply gets old and is deleted with the ride.
    }
  }

  Future<void> refresh() async {
    final trip = _tripId;
    if (trip == null || _busy || _ended) return;
    final me = _isFresh ? _me : null;
    if (me == null && !_watched && _ride != null) return; // nothing to do
    _busy = true;
    try {
      if (_route == null) {
        final (ride, route) = await _repository.open(trip);
        if (_tripId != trip) return;
        _ride = ride;
        _route = route;
      } else {
        final ride = me == null
            ? await _repository.look(trip)
            : await _repository.send(trip, me);
        if (_tripId != trip) return;
        _ride = ride;
      }
      _error = null;
    } on ApiException catch (e) {
      if (_tripId != trip) return;
      if (e.statusCode == 404) {
        _end();
      } else {
        _error = e.message;
      }
    } finally {
      _busy = false;
    }
    notifyListeners();
  }

  /// Never send an old position as if it were new (GPS lost in a tunnel). A
  /// browser only reports changes, so there the last one stays valid.
  bool get _isFresh =>
      _positions != null &&
      _meAt != null &&
      (kIsWeb || DateTime.now().difference(_meAt!).inSeconds < 30);

  void _end() {
    _ended = true;
    _timer?.cancel();
    _positions?.cancel();
    _positions = null;
  }

  void _reset() {
    _timer?.cancel();
    _timer = null;
    _positions?.cancel();
    _positions = null;
    _tripId = null;
    _ride = null;
    _route = null;
    _me = null;
    _meAt = null;
    _error = null;
    _ended = false;
    _wantsToShare = true;
    _locationOff = false;
  }

  /// Logged out.
  void stop() {
    if (_tripId == null) return;
    _reset();
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _positions?.cancel();
    super.dispose();
  }
}
