import '../../../core/network/api_client.dart';
import '../../../core/storage/token_storage.dart';
import 'app_user.dart';

/// All authentication calls to the backend.
class AuthRepository {
  AuthRepository(this._api, this._tokens);

  final ApiClient _api;
  final TokenStorage _tokens;

  Future<bool> get hasSession async => await _tokens.accessToken != null;

  /// POST /auth/login/ — saves the tokens and returns the user.
  /// Without [keepSignedIn] they are forgotten when the app closes.
  Future<AppUser> login({
    required String email,
    required String password,
    bool keepSignedIn = true,
  }) async {
    final data = await _api.post(
      '/auth/login/',
      data: {'email': email.trim().toLowerCase(), 'password': password},
      options: ApiClient.public,
    );
    await _tokens.save(
      access: data['access'] as String,
      refresh: data['refresh'] as String,
      keep: keepSignedIn,
    );
    return AppUser.fromJson(data['user'] as Map<String, dynamic>);
  }

  /// POST /auth/register/ — creates the account and emails a 6-digit code.
  Future<void> register({
    required String firstName,
    required String email,
    required String password,
    required String cnic,
  }) async {
    await _api.post(
      '/auth/register/',
      data: {
        'first_name': firstName.trim(),
        'email': email.trim().toLowerCase(),
        'password': password,
        'cnic': cnic,
      },
      options: ApiClient.public,
    );
  }

  /// POST /auth/verify-email/ — on success the backend logs the user in.
  Future<AppUser> verifyEmail({
    required String email,
    required String otp,
  }) async {
    final data = await _api.post(
      '/auth/verify-email/',
      data: {'email': email.trim().toLowerCase(), 'otp': otp},
      options: ApiClient.public,
    );
    await _tokens.save(
      access: data['access'] as String,
      refresh: data['refresh'] as String,
      keep: true,
    );
    return AppUser.fromJson(data['user'] as Map<String, dynamic>);
  }

  /// POST /auth/resend-otp/ — sends a fresh code (backend allows one per minute).
  Future<void> resendOtp(String email) async {
    await _api.post(
      '/auth/resend-otp/',
      data: {'email': email.trim().toLowerCase()},
      options: ApiClient.public,
    );
  }

  /// POST /auth/forgot-password/ — emails a code if the account exists.
  Future<void> forgotPassword(String email) => _api.post(
    '/auth/forgot-password/',
    data: {'email': email.trim().toLowerCase()},
    options: ApiClient.public,
  );

  /// POST /auth/reset-password/ — the emailed code sets a new password.
  Future<void> resetPassword({
    required String email,
    required String otp,
    required String newPassword,
  }) => _api.post(
    '/auth/reset-password/',
    data: {
      'email': email.trim().toLowerCase(),
      'otp': otp,
      'new_password': newPassword,
    },
    options: ApiClient.public,
  );

  /// Signs out every other phone; this one gets new tokens.
  Future<void> changePassword(String oldPassword, String newPassword) async {
    final data = await _api.post(
      '/profile/change-password/',
      data: {'old_password': oldPassword, 'new_password': newPassword},
    );
    await _tokens.save(
      access: data['access'] as String,
      refresh: data['refresh'] as String,
    );
  }

  /// GET /profile/ — the current user (used to restore a saved session).
  Future<AppUser> fetchProfile() async =>
      AppUser.fromJson(await _api.get('/profile/'));

  /// POST /auth/logout/ — blacklists the refresh token, then forgets both tokens.
  Future<void> logout() async {
    final refresh = await _tokens.refreshToken;
    try {
      if (refresh != null) {
        await _api.post('/auth/logout/', data: {'refresh': refresh});
      }
    } catch (_) {
      // Logging out locally must always work, even offline.
    } finally {
      await _tokens.clear();
    }
  }
}
