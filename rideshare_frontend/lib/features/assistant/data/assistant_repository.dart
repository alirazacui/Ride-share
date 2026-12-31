import 'package:flutter/services.dart';

import '../../../core/network/api_client.dart';
import '../../rides/data/ride.dart';

/// A button under an answer. Nothing happens before the user taps it.
class AssistantAction {
  const AssistantAction({
    required this.label,
    required this.method,
    required this.path,
    required this.done,
    this.data = const {},
    this.sure,
    this.show,
    this.danger = false,
  });

  final String label;

  /// POST, or LANGUAGE, which only the app itself can do.
  final String method;
  final String path;
  final Map<String, dynamic> data;

  /// Said afterwards. {0} is the field [show] of the reply.
  final String done;
  final String? show;

  /// Asked once more before it is sent.
  final String? sure;
  final bool danger;

  factory AssistantAction.fromJson(Map<String, dynamic> json) =>
      AssistantAction(
        label: json['label'] as String,
        method: json['method'] as String,
        path: json['path'] as String,
        data: json['data'] as Map<String, dynamic>? ?? const {},
        done: json['done'] as String,
        sure: json['sure'] as String?,
        show: json['show'] as String?,
        danger: json['danger'] as bool? ?? false,
      );
}

class AssistantAnswer {
  const AssistantAnswer({
    required this.id,
    required this.text,
    required this.suggestions,
    this.screen,
    this.ride,
    this.rides = const [],
    this.actions = const [],
  });

  /// Rides the answer is about, the best first.
  final List<Ride> rides;
  final List<AssistantAction> actions;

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
        rides: [
          for (final r in json['rides'] as List? ?? const [])
            Ride.fromJson(r as Map<String, dynamic>),
        ],
        actions: [
          for (final a in json['actions'] as List? ?? const [])
            AssistantAction.fromJson(a as Map<String, dynamic>),
        ],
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

  /// Does what a button says, with the same request as the app's own screens.
  /// Returns what to tell the user.
  Future<String> perform(AssistantAction action) async {
    final reply = await _api.post(action.path, data: action.data);
    final value = '${reply[action.show] ?? ''}';
    if (action.show == 'url') {
      await Clipboard.setData(ClipboardData(text: value));
    }
    return action.done.replaceAll('{0}', value);
  }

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
