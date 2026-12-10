import 'package:flutter/foundation.dart';

/// Where the Django backend lives.
///
/// Default: Android emulator -> 10.0.2.2 (your PC), everything else -> 127.0.0.1.
/// On a real phone, run with your PC's Wi-Fi IP:
///   flutter run --dart-define=API_BASE_URL=http://192.168.1.10:8000
abstract final class ApiConfig {
  static const String _override = String.fromEnvironment('API_BASE_URL');

  static String get serverUrl {
    if (_override.isNotEmpty) return _override;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000';
    }
    return 'http://127.0.0.1:8000';
  }

  static String get apiUrl => '$serverUrl/api/v1';

  static const Duration timeout = Duration(seconds: 20);
}
