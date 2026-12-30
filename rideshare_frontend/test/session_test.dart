import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rideshare_frontend/core/network/api_client.dart';
import 'package:rideshare_frontend/core/network/api_exception.dart';
import 'package:rideshare_frontend/core/storage/token_storage.dart';

class _Tokens extends TokenStorage {
  String? access = 'old', refresh = 'r';

  @override
  Future<String?> get accessToken async => access;
  @override
  Future<String?> get refreshToken async => refresh;
  @override
  Future<void> clear() async => access = refresh = null;
}

/// The profile answers 401. Renewing the token goes to the real address,
/// where no server runs in this test.
class _Expired implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions o, _, _) async =>
      ResponseBody.fromString(
        '{"detail":"expired"}',
        401,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  @override
  void close({bool force = false}) {}
}

class _NoNetwork extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..connectionFactory = (_, _, _) =>
            throw const SocketException('no network');
}

void main() {
  test('a lost connection while renewing does not sign the user out', () async {
    HttpOverrides.global = _NoNetwork();
    addTearDown(() => HttpOverrides.global = null);
    final tokens = _Tokens();
    var expired = 0;
    final api = ApiClient(tokens, onSessionExpired: () => expired++)
      ..dio.httpClientAdapter = _Expired();
    await expectLater(api.get('/profile/'), throwsA(isA<ApiException>()));
    expect((tokens.refresh, expired), ('r', 0));

    // Without a refresh token there is nothing left to try.
    tokens.refresh = null;
    await expectLater(api.get('/profile/'), throwsA(isA<ApiException>()));
    expect((tokens.access, expired), (null, 1));
  });
}
