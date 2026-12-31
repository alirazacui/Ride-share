import '../maps/data/geo_service.dart';
import '../rides/data/rides_repository.dart';
import '../rides/presentation/create/route_map_screen.dart';
import 'data/assistant_repository.dart';

/// What the assistant says next.
class RideStep {
  const RideStep(
    this.text, {
    this.choices = const [],
    this.ready = false,
    this.over = false,
  });

  final String text;

  /// Buttons under the message.
  final List<String> choices;

  /// Everything is known: the ride can be checked and posted.
  final bool ready;

  /// The conversation about this ride has ended.
  final bool over;
}

/// Collects the parts of a ride one by one. It never posts anything: the user
/// checks the ride, the vehicle and the price on the normal screen.
class RideChat {
  RideChat(this._repo, this._geo);

  final AssistantRepository _repo;
  final GeoService _geo;

  Place? from;
  Place? to;
  DateTime? departure;
  int? seats;
  RoadRoute? _road;

  String? _toText;

  /// Places found for the last question, to choose from.
  List<Place> _found = const [];

  static const stop = 'Stop';
  static final _stopWords = RegExp(
    r'^\s*(stop|cancel|no|never ?mind|chh?oro|rehne do|nahi|nahin|band karo|'
    r'رہنے دو|چھوڑو|نہیں|بند کرو|رکو)\s*[.!]?\s*$',
    caseSensitive: false,
  );

  RouteDraft get draft => RouteDraft(
    stops: [
      for (final p in [from!, to!])
        StopInput(
          name: p.name,
          address: p.address,
          latitude: p.position.latitude,
          longitude: p.position.longitude,
        ),
    ],
    road: _road,
  );

  Future<RideStep> start(RideWish wish) async {
    departure = wish.departure;
    seats = wish.seats;
    _toText = wish.to;
    return wish.from == null ? _next() : _search(wish.from!);
  }

  Future<RideStep> answer(String text) async {
    if (_stopWords.hasMatch(text)) {
      return const RideStep('Okay, I stopped. No ride was posted.', over: true);
    }
    final chosen = _found.where((p) => _label(p) == text).firstOrNull;
    if (chosen != null) return _use(chosen);

    if (from == null || to == null) {
      final wish = await _repo.rideDetails(text);
      departure ??= wish.departure;
      seats ??= wish.seats;
      if (from == null) {
        _toText = wish.to ?? _toText;
        return _search(wish.from ?? text);
      }
      return _search(wish.to ?? wish.from ?? text);
    }
    final wish = await _repo.rideDetails(text);
    if (departure == null) {
      if (wish.departure == null) {
        return const RideStep(
          'I did not understand the time. Please write the day and the hour, '
          'like: tomorrow 8 am.',
          choices: [stop],
        );
      }
      departure = wish.departure;
      seats ??= wish.seats;
      return _next();
    }
    seats = wish.seats ?? int.tryParse(text.trim());
    if (seats != null && (seats! < 1 || seats! > 60)) seats = null;
    return _next();
  }

  static String _label(Place p) => p.address.isEmpty ? p.name : p.address;

  Future<RideStep> _search(String text) async {
    try {
      final places = await _geo
          .search(text)
          // The free place search is slow at times: one more try.
          .onError((_, _) => _geo.search(text));
      // The same name twice would look like the same button twice.
      final names = <String>{};
      _found = places.where((p) => names.add(_label(p))).take(3).toList();
    } catch (_) {
      return const RideStep(
        'The place search does not answer. Please try again in a moment.',
        choices: [stop],
      );
    }
    if (_found.isEmpty) {
      return RideStep(
        'I could not find "$text". Please write it with the city, like: '
        'Kalma Chowk Lahore.',
        choices: const [stop],
      );
    }
    return RideStep(
      from == null ? 'Which one do you start from?' : 'Which one do you go to?',
      choices: [for (final p in _found) _label(p), stop],
    );
  }

  Future<RideStep> _use(Place place) async {
    _found = const [];
    if (from == null) {
      from = place;
      final next = _toText;
      _toText = null;
      return next == null ? _next() : _search(next);
    }
    if (place.position == from!.position) {
      return const RideStep(
        'That is where you start. Where do you want to go?',
        choices: [stop],
      );
    }
    to = place;
    return _next();
  }

  Future<RideStep> _next() async {
    if (from == null) {
      return const RideStep(
        'Where do you start? Write the place and the city.',
        choices: [stop],
      );
    }
    if (to == null) {
      return const RideStep('And where do you go?', choices: [stop]);
    }
    if (departure == null) {
      return const RideStep(
        'When do you leave? For example: tomorrow 8 am.',
        choices: [stop],
      );
    }
    if (seats == null) {
      return const RideStep(
        'How many seats do you offer?',
        choices: ['1', '2', '3', '4', stop],
      );
    }
    try {
      _road = await _geo.route([from!.position, to!.position]);
    } catch (_) {
      // The straight line is used instead.
    }
    return const RideStep(
      'Your ride is ready. Please check it, choose your vehicle and the '
      'price, and post it.',
      ready: true,
      over: true,
    );
  }
}
