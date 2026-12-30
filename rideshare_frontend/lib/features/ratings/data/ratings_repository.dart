import '../../../core/network/api_client.dart';

/// One rating somebody received. The server never says who gave it.
class Review {
  const Review({required this.score, required this.comment, required this.at});

  final int score;
  final String comment;
  final DateTime at;

  factory Review.fromJson(Map<String, dynamic> json) => Review(
    score: json['score'] as int,
    comment: json['comment'] as String? ?? '',
    at: DateTime.parse(json['created_at'] as String).toLocal(),
  );
}

class RatingsRepository {
  RatingsRepository(this._api);

  final ApiClient _api;

  /// Newest first.
  Future<(List<Review>, bool hasMore)> reviews(
    int userId, {
    required bool asDriver,
    int page = 1,
  }) async {
    final data = await _api.get(
      '/reviews/',
      query: {
        'user': '$userId',
        'role': asDriver ? 'driver' : 'passenger',
        'page': '$page',
      },
    );
    return (
      [
        for (final item in data['results'] as List)
          Review.fromJson(item as Map<String, dynamic>),
      ],
      data['next'] != null,
    );
  }
}
