import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Keeps the JWT tokens in the platform's secure storage (Keystore/Keychain),
/// or only in memory when the user did not tick "Keep me signed in": then
/// closing the app signs them out.
class TokenStorage {
  TokenStorage([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const _accessKey = 'access_token';
  static const _refreshKey = 'refresh_token';

  bool _keep = true;
  String? _access;
  String? _refresh;

  Future<String?> get accessToken async =>
      _keep ? _storage.read(key: _accessKey) : _access;
  Future<String?> get refreshToken async =>
      _keep ? _storage.read(key: _refreshKey) : _refresh;

  /// [keep] is chosen at login; renewing the tokens leaves it as it was.
  Future<void> save({
    required String access,
    String? refresh,
    bool? keep,
  }) async {
    if (keep != null && keep != _keep) {
      await clear(); // nothing may stay behind in the other place
      _keep = keep;
    }
    if (!_keep) {
      _access = access;
      _refresh = refresh ?? _refresh;
      return;
    }
    await _storage.write(key: _accessKey, value: access);
    if (refresh != null) await _storage.write(key: _refreshKey, value: refresh);
  }

  Future<void> clear() async {
    _access = _refresh = null;
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
  }
}
