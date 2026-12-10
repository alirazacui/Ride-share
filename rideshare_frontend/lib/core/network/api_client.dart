import 'package:dio/dio.dart';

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
          if (canRetry && await _refreshAccessToken()) {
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
              request.extra['auth'] != false) {
            await _tokens.clear();
            onSessionExpired?.call();
          }
          handler.next(error);
        },
      ),
    );
  }

  final Dio dio;
  final TokenStorage _tokens;

  /// Called when the session cannot be refreshed (user must log in again).
  void Function()? onSessionExpired;

  Future<bool>? _refreshing;

  /// Several requests may fail at once; they all share one refresh call.
  Future<bool> _refreshAccessToken() {
    return _refreshing ??= () async {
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
      } on DioException {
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

  Future<Map<String, dynamic>> patch(String path, {Object? data}) =>
      _send(() => dio.patch<Map<String, dynamic>>(path, data: data));

  Future<Map<String, dynamic>> _send(
    Future<Response<Map<String, dynamic>>> Function() request,
  ) async {
    try {
      final response = await request();
      return response.data ?? const {};
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }
}
