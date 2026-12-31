import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../config/api_config.dart';
import '../storage/token_storage.dart';
import 'api_exception.dart';

/// HTTP client for the backend.
///
/// * Adds `Authorization: Bearer <access>` to every request.
/// * When the access token has expired (401), refreshes it once and retries.
/// * Converts every failure into an [ApiException].
class ApiClient {
  ApiClient(this._tokens, {this.onSessionExpired})
    : dio = Dio(
        BaseOptions(
          baseUrl: ApiConfig.apiUrl,
          connectTimeout: ApiConfig.timeout,
          receiveTimeout: ApiConfig.timeout,
          headers: {'Accept': 'application/json'},
        ),
      ) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          options.baseUrl = ApiConfig.apiUrl; // may change in test builds
          final token = await _tokens.accessToken;
          if (token != null && options.extra['auth'] != false) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          handler.next(options);
        },
        onError: (error, handler) async {
          final request = error.requestOptions;
          final canRetry =
              error.response?.statusCode == 401 &&
              request.extra['auth'] != false &&
              request.extra['retried'] != true;
          final renewed = canRetry && await _refreshAccessToken();
          if (renewed) {
            request.extra['retried'] = true;
            request.headers['Authorization'] =
                'Bearer ${await _tokens.accessToken}';
            try {
              return handler.resolve(await dio.fetch(request));
            } on DioException catch (e) {
              return handler.next(e);
            }
          }
          if (error.response?.statusCode == 401 &&
              request.extra['auth'] != false &&
              !_refreshUnreachable) {
            await _tokens.clear();
            onSessionExpired?.call();
          }
          handler.next(error);
        },
      ),
    );
  }

  final Dio dio;

  /// The last request got no answer (no internet, or the server is down).
  final offline = ValueNotifier(false);

  /// Asks the server for any answer at all, and ends [offline] when one comes.
  Future<void> checkConnection() async {
    try {
      await dio.get<dynamic>(
        '/',
        options: Options(extra: {'auth': false}, validateStatus: (_) => true),
      );
      offline.value = false;
    } on DioException {
      // Still away.
    }
  }

  ApiException _failed(DioException error) {
    final e = ApiException.fromDio(error);
    offline.value = e.isNetworkError;
    return e;
  }

  final TokenStorage _tokens;

  /// Called when the session cannot be refreshed (user must log in again).
  void Function()? onSessionExpired;

  Future<bool>? _refreshing;

  /// The last refresh got no answer. The session may still be fine, so a bad
  /// connection does not sign the user out.
  bool _refreshUnreachable = false;

  /// Several requests may fail at once; they all share one refresh call.
  Future<bool> _refreshAccessToken() {
    return _refreshing ??= () async {
      _refreshUnreachable = false;
      try {
        final refresh = await _tokens.refreshToken;
        if (refresh == null) return false;
        final response = await Dio(BaseOptions(baseUrl: ApiConfig.apiUrl))
            .post<Map<String, dynamic>>(
              '/auth/token/refresh/',
              data: {'refresh': refresh},
            );
        final data = response.data!;
        await _tokens.save(
          access: data['access'] as String,
          refresh: data['refresh'] as String?,
        );
        return true;
      } on DioException catch (e) {
        final status = e.response?.statusCode;
        _refreshUnreachable = status == null || status >= 500;
        return false;
      } finally {
        _refreshing = null;
      }
    }();
  }

  /// Options for endpoints that must not send a token (login, register…).
  static Options get public => Options(extra: {'auth': false});

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, dynamic>? query,
  }) =>
      _send(() => dio.get<Map<String, dynamic>>(path, queryParameters: query));

  Future<Map<String, dynamic>> post(
    String path, {
    Object? data,
    Options? options,
  }) => _send(
    () => dio.post<Map<String, dynamic>>(path, data: data, options: options),
  );

  Future<Map<String, dynamic>> put(String path, {Object? data}) =>
      _send(() => dio.put<Map<String, dynamic>>(path, data: data));

  Future<Map<String, dynamic>> patch(String path, {Object? data}) =>
      _send(() => dio.patch<Map<String, dynamic>>(path, data: data));

  Future<void> delete(String path) async {
    try {
      await dio.delete<dynamic>(path);
      offline.value = false;
    } on DioException catch (e) {
      throw _failed(e);
    }
  }

  Future<Map<String, dynamic>> _send(
    Future<Response<Map<String, dynamic>>> Function() request,
  ) async {
    try {
      final response = await request();
      offline.value = false;
      return response.data ?? const {};
    } on DioException catch (e) {
      throw _failed(e);
    }
  }
}
