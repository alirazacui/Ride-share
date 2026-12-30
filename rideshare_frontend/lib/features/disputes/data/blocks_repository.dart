import '../../../core/network/api_client.dart';

class BlockedPerson {
  const BlockedPerson({
    required this.id,
    required this.name,
    required this.since,
  });

  /// Of the block, not of the person.
  final int id;
  final String name;
  final DateTime since;

  factory BlockedPerson.fromJson(Map<String, dynamic> json) => BlockedPerson(
    id: json['id'] as int,
    name: (json['user'] as Map<String, dynamic>)['full_name'] as String? ?? '',
    since: DateTime.parse(json['created_at'] as String).toLocal(),
  );
}

class BlocksRepository {
  BlocksRepository(this._api);

  final ApiClient _api;

  Future<List<BlockedPerson>> list() async {
    final data = await _api.get('/blocks/', query: {'page_size': '100'});
    return [
      for (final b in data['results'] as List)
        BlockedPerson.fromJson(b as Map<String, dynamic>),
    ];
  }

  /// Blocks the other person of a booking.
  Future<void> block(int bookingId) =>
      _api.post('/blocks/', data: {'booking': bookingId});

  Future<void> unblock(int id) => _api.delete('/blocks/$id/');
}
