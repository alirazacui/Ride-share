import 'package:flutter/foundation.dart';

import '../../core/network/api_exception.dart';
import 'data/app_user.dart';
import 'data/auth_repository.dart';

enum AuthStatus { unknown, authenticated, unauthenticated }

/// App-wide login state. Screens listen to it through Provider.
class AuthController extends ChangeNotifier {
  AuthController(this._repository);

  final AuthRepository _repository;

  AuthStatus _status = AuthStatus.unknown;
  AppUser? _user;

  AuthStatus get status => _status;
  AppUser? get user => _user;
  bool get isLoggedIn => _status == AuthStatus.authenticated;

  /// Called on app start (during the splash): reuse saved tokens if still valid.
  Future<void> restoreSession() async {
    if (!await _repository.hasSession) {
      _set(AuthStatus.unauthenticated, null);
      return;
    }
    try {
      _set(AuthStatus.authenticated, await _repository.fetchProfile());
    } on ApiException catch (e) {
      if (e.isNetworkError) {
        // Open the app anyway: Home loads the user when the internet is back.
        _set(AuthStatus.authenticated, null);
        return;
      }
      await _repository.logout();
      _set(AuthStatus.unauthenticated, null);
    }
  }

  /// Throws [ApiException] with a readable message on failure.
  Future<void> login(
    String email,
    String password, {
    bool keepSignedIn = true,
  }) async {
    final user = await _repository.login(
      email: email,
      password: password,
      keepSignedIn: keepSignedIn,
    );
    _set(AuthStatus.authenticated, user);
  }

  /// Throws [ApiException]; field problems are in `fieldErrors`.
  Future<void> register({
    required String firstName,
    required String email,
    required String password,
    required String cnic,
  }) => _repository.register(
    firstName: firstName,
    email: email,
    password: password,
    cnic: cnic,
  );

  /// Verifies the emailed code; the user is logged in on success.
  Future<void> verifyEmail(String email, String otp) async {
    final user = await _repository.verifyEmail(email: email, otp: otp);
    _set(AuthStatus.authenticated, user);
  }

  Future<void> resendOtp(String email) => _repository.resendOtp(email);

  Future<void> forgotPassword(String email) =>
      _repository.forgotPassword(email);

  Future<void> resetPassword({
    required String email,
    required String otp,
    required String newPassword,
  }) => _repository.resetPassword(
    email: email,
    otp: otp,
    newPassword: newPassword,
  );

  Future<void> changePassword(String oldPassword, String newPassword) =>
      _repository.changePassword(oldPassword, newPassword);

  /// Replace the cached user after a profile change (e.g. a picture upload).
  void updateUser(AppUser user) {
    if (_status == AuthStatus.authenticated) {
      _set(AuthStatus.authenticated, user);
    }
  }

  /// Re-load the user from the server (e.g. to see if the admin verified them).
  Future<void> refreshUser() async {
    if (_status != AuthStatus.authenticated) return;
    _set(AuthStatus.authenticated, await _repository.fetchProfile());
  }

  Future<void> logout() async {
    await _repository.logout();
    _set(AuthStatus.unauthenticated, null);
  }

  /// Called by the API client when tokens can no longer be refreshed.
  void sessionExpired() => _set(AuthStatus.unauthenticated, null);

  void _set(AuthStatus status, AppUser? user) {
    _status = status;
    _user = user;
    notifyListeners();
  }
}
