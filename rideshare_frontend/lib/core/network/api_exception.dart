import 'package:dio/dio.dart';

/// A user-friendly error built from the backend's response.
///
/// Backend errors look like {"detail": "...", "code": "..."} for business rules,
/// or {"field": ["message"]} for form validation.
class ApiException implements Exception {
  ApiException(
    this.message, {
    this.code,
    this.statusCode,
    this.fieldErrors = const {},
  });

  static const offline =
      'Cannot reach the server. Check your internet connection and try again.';

  final String message;
  final String? code;
  final int? statusCode;
  final Map<String, String> fieldErrors;

  bool get isNetworkError => code == 'network_error';

  factory ApiException.fromDio(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.connectionError:
        return ApiException(offline, code: 'network_error');
      default:
        break;
    }

    final status = error.response?.statusCode;
    final data = error.response?.data;
    if (data is Map) {
      final detail = _text(data['detail']);
      final code = _text(data['code']);
      final fields = <String, String>{};
      data.forEach((key, value) {
        if (key == 'detail' || key == 'code') return;
        final text = _text(value);
        if (text != null) fields['$key'] = text;
      });
      final message =
          detail ??
          fields['non_field_errors'] ??
          (fields.isNotEmpty ? fields.values.first : null) ??
          'Something went wrong. Please try again.';
      return ApiException(
        message,
        code: code,
        statusCode: status,
        fieldErrors: fields,
      );
    }
    return ApiException(
      status != null && status >= 500
          ? 'Server error. Please try again in a moment.'
          : 'Something went wrong. Please try again.',
      statusCode: status,
    );
  }

  static String? _text(Object? value) {
    if (value is String) return value;
    if (value is List && value.isNotEmpty) return _text(value.first);
    return null;
  }

  @override
  String toString() => 'ApiException($statusCode, $code): $message';
}
