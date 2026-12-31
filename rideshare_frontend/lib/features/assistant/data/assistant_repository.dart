import '../../../core/network/api_client.dart';

class AssistantAnswer {
  const AssistantAnswer({
    required this.id,
    required this.text,
    required this.suggestions,
    this.screen,
    this.ride,
  });

  /// What the user already said about a ride to create.
  final RideWish? ride;

  final int id;
  final String text;

  /// Where the app can take the user: find, rides, profile, offer, sos, team.
  final String? screen;
  final List<String> suggestions;

  factory AssistantAnswer.fromJson(Map<String, dynamic> json) =>
      AssistantAnswer(
        id: json['id'] as int,
        text: json['text'] as String,
        screen: json['screen'] as String?,
        suggestions: List<String>.from(json['suggestions'] as List? ?? []),
        ride: json['ride'] == null
            ? null
            : RideWish.fromJson(json['ride'] as Map<String, dynamic>),
      );
}

/// The parts of a ride found in a sentence; null when not mentioned.
class RideWish {
  const RideWish({this.from, this.to, this.departure, this.seats});

  final String? from;
  final String? to;
  final DateTime? departure;
  final int? seats;

  factory RideWish.fromJson(Map<String, dynamic> json) => RideWish(
    from: json['from'] as String?,
    to: json['to'] as String?,
    departure: DateTime.tryParse('${json['departure']}')?.toLocal(),
    seats: json['seats'] as int?,
  );
}

class TeamMessage {
  const TeamMessage({
    required this.id,
    required this.fromTeam,
    required this.text,
    required this.at,
  });

  final int id;
  final bool fromTeam;
  final String text;
  final DateTime at;

  factory TeamMessage.fromJson(Map<String, dynamic> json) => TeamMessage(
    id: json['id'] as int,
    fromTeam: json['from_team'] as bool,
    text: json['text'] as String,
    at: DateTime.parse(json['created_at'] as String).toLocal(),
  );
}

class AssistantRepository {
  AssistantRepository(this._api);

  final ApiClient _api;

  Future<List<String>> suggestions() async => List<String>.from(
    (await _api.get('/assistant/suggestions/'))['suggestions'] as List,
  );

  Future<AssistantAnswer> ask(String text) async => AssistantAnswer.fromJson(
    await _api.post('/assistant/ask/', data: {'text': text}),
  );

  /// Reads places, time and seats from a sentence.
  Future<RideWish> rideDetails(String text) async => RideWish.fromJson(
    await _api.post('/assistant/ride-details/', data: {'text': text}),
  );

  Future<void> feedback(int id, {required bool helped}) =>
      _api.post('/assistant/$id/feedback/', data: {'helped': helped});

  /// Everything said with our team, oldest first.
  Future<List<TeamMessage>> teamMessages() async {
    final data = await _api.get('/support/', query: {'page_size': '10'});
    return [
      for (final t in (data['results'] as List).reversed)
        ..._messages(t as Map<String, dynamic>),
    ]..sort((a, b) => a.id.compareTo(b.id));
  }

  Future<void> writeToTeam(String text) =>
      _api.post('/support/', data: {'text': text});

  static List<TeamMessage> _messages(Map<String, dynamic> ticket) => [
    for (final m in ticket['messages'] as List)
      TeamMessage.fromJson(m as Map<String, dynamic>),
  ];
}
