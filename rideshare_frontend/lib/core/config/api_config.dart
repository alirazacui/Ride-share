import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where the Django backend lives.
///
/// Default: Android emulator -> 10.0.2.2 (your PC), everything else -> 127.0.0.1.
/// On a real phone, run with your PC's Wi-Fi IP:
///   flutter run --dart-define=API_BASE_URL=http://192.168.1.10:8000
abstract final class ApiConfig {
  static const String _override = String.fromEnvironment('API_BASE_URL');

  /// Test APKs let the tester type the server address on the login page,
  /// because the address of a laptop on Wi-Fi can change.
  static const bool testBuild = bool.fromEnvironment('TEST_BUILD');

  static const _storage = FlutterSecureStorage();
  static const _key = 'server_url';
  static String? _chosen;

  /// Call once before the first request.
  static Future<void> load() async {
    if (!testBuild) return;
    try {
      _chosen = await _storage.read(key: _key);
    } catch (_) {} // the built-in address still works
  }

  static Future<void> choose(String url) async {
    await _storage.write(key: _key, value: url);
    _chosen = url;
  }

  /// "192.168.1.5" becomes "http://192.168.1.5:8000"; null if it is no address.
  static String? parseServer(String text) {
    var value = text.trim();
    if (value.isEmpty) return null;
    final typedScheme = value.contains('://');
    if (!typedScheme) value = 'http://$value';
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !(uri.isScheme('http') || uri.isScheme('https')) ||
        !RegExp(r'^[a-zA-Z0-9.-]+$').hasMatch(uri.host)) {
      return null;
    }
    final port = uri.hasPort
        ? ':${uri.port}'
        : typedScheme
        ? ''
        : ':8000';
    return '${uri.scheme}://${uri.host}$port';
  }

  static String get serverUrl {
    if (_chosen != null) return _chosen!;
    if (_override.isNotEmpty) return _override;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000';
    }
    return 'http://127.0.0.1:8000';
  }

  static String get apiUrl => '$serverUrl/api/v1';

  static const Duration timeout = Duration(seconds: 20);
}
