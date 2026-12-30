import '../../../core/network/api_client.dart';
import 'payment.dart';

/// Money earned as a driver or spent as a passenger. Every user has both.
class PaymentsRepository {
  PaymentsRepository(this._api);

  final ApiClient _api;

  static Map<String, dynamic> _role(bool asDriver) => {
    'role': asDriver ? 'driver' : 'passenger',
  };

  Future<MoneySummary> summary({required bool asDriver}) async =>
      MoneySummary.fromJson(
        await _api.get('/payments/summary/', query: _role(asDriver)),
      );

  /// Newest first.
  Future<(List<PaymentLine>, bool hasMore)> list({
    required bool asDriver,
    int page = 1,
  }) async {
    final data = await _api.get(
      '/payments/',
      query: {..._role(asDriver), 'page': '$page'},
    );
    return (
      [
        for (final item in data['results'] as List)
          PaymentLine.fromJson(item as Map<String, dynamic>),
      ],
      data['next'] != null,
    );
  }
}
