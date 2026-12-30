import 'package:dio/dio.dart' show FormData;

import '../../../core/config/api_config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/photo_picker.dart';

class DisputeEvent {
  const DisputeEvent({
    required this.action,
    required this.label,
    required this.isMine,
    required this.text,
    required this.at,
    this.imageUrl,
  });

  /// OPENED, ASKED, ANSWERED, NO_ANSWER, DECIDED or APPEALED.
  final String action;
  final String label;
  final bool isMine;
  final String text;
  final String? imageUrl;
  final DateTime at;

  factory DisputeEvent.fromJson(Map<String, dynamic> json) {
    final image = json['image'] as String?;
    return DisputeEvent(
      action: json['action'] as String,
      label: json['label'] as String? ?? '',
      isMine: json['is_mine'] as bool? ?? false,
      text: json['text'] as String? ?? '',
      imageUrl: image == null || image.isEmpty
          ? null
          : (image.startsWith('http') ? image : '${ApiConfig.serverUrl}$image'),
      at: DateTime.parse(json['created_at'] as String).toLocal(),
    );
  }
}

class Dispute {
  const Dispute({
    required this.id,
    required this.category,
    required this.categoryLabel,
    required this.route,
    required this.other,
    required this.isReporter,
    required this.status,
    required this.decision,
    required this.mustAnswer,
    required this.canAppeal,
    required this.createdAt,
    required this.events,
  });

  final int id;
  final String category;
  final String categoryLabel;
  final String route;
  final String other;
  final bool isReporter;

  /// OPEN, WAITING or RESOLVED.
  final String status;

  /// UPHELD, DISMISSED or empty.
  final String decision;
  final bool mustAnswer;
  final bool canAppeal;
  final DateTime createdAt;
  final List<DisputeEvent> events;

  factory Dispute.fromJson(Map<String, dynamic> json) => Dispute(
    id: json['id'] as int,
    category: json['category'] as String,
    categoryLabel: json['category_label'] as String? ?? '',
    route: json['route'] as String? ?? '',
    other: json['other'] as String? ?? '',
    isReporter: json['is_reporter'] as bool? ?? true,
    status: json['status'] as String,
    decision: json['decision'] as String? ?? '',
    mustAnswer: json['must_answer'] as bool? ?? false,
    canAppeal: json['can_appeal'] as bool? ?? false,
    createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
    events: [
      for (final e in json['events'] as List? ?? const [])
        DisputeEvent.fromJson(e as Map<String, dynamic>),
    ],
  );
}

class DisputesRepository {
  DisputesRepository(this._api);

  final ApiClient _api;

  Future<List<Dispute>> list() async {
    final data = await _api.get('/disputes/', query: {'page_size': '50'});
    return [
      for (final d in data['results'] as List)
        Dispute.fromJson(d as Map<String, dynamic>),
    ];
  }

  Future<Dispute> load(int id) async =>
      Dispute.fromJson(await _api.get('/disputes/$id/'));

  Future<Dispute> report({
    required int bookingId,
    required String category,
    required String text,
    PickedPhoto? photo,
  }) => _post('/disputes/', text, photo, {
    'booking': '$bookingId',
    'category': category,
  });

  Future<Dispute> answer(int id, String text, {PickedPhoto? photo}) =>
      _post('/disputes/$id/answer/', text, photo);

  Future<Dispute> appeal(int id, String text, {PickedPhoto? photo}) =>
      _post('/disputes/$id/appeal/', text, photo);

  Future<Dispute> _post(
    String path,
    String text,
    PickedPhoto? photo, [
    Map<String, String> more = const {},
  ]) async => Dispute.fromJson(
    await _api.post(
      path,
      data: FormData.fromMap({
        ...more,
        'text': text,
        'image': ?photo?.toMultipart(),
      }),
    ),
  );
}
