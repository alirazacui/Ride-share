import 'package:dio/dio.dart';

import '../../../core/utils/photo_picker.dart';

import '../../../core/network/api_client.dart';
import '../../auth/data/app_user.dart';

/// Profile document fields the wizard uploads (names match the backend).
enum ProfileDocument {
  cnicFront('cnic_front'),
  cnicBack('cnic_back'),
  licenseFront('license_front'),
  licenseBack('license_back');

  const ProfileDocument(this.field);
  final String field;
}

/// Profile completion calls: basic info, document pictures, submit for review.
class ProfileRepository {
  ProfileRepository(this._api);

  final ApiClient _api;

  Future<AppUser> fetch() async =>
      AppUser.fromJson(await _api.get('/profile/'));

  Future<AppUser> updateBasicInfo({
    required String gender,
    required String phone,
  }) async => AppUser.fromJson(
    await _api.patch('/profile/', data: {'gender': gender, 'phone': phone}),
  );

  Future<AppUser> setPersonalRecommendations(bool on) async => AppUser.fromJson(
    await _api.patch('/profile/', data: {'personal_recommendations': on}),
  );

  Future<AppUser> savePhoto(PickedPhoto photo) async => AppUser.fromJson(
    await _api.patch(
      '/profile/',
      data: FormData.fromMap({'profile_photo': photo.toMultipart()}),
    ),
  );

  Future<AppUser> updateContact({
    required String phone,
    required String address,
    PickedPhoto? photo,
  }) async => AppUser.fromJson(
    await _api.patch(
      '/profile/',
      data: FormData.fromMap({
        'phone': phone,
        'address': address,
        if (photo != null) 'profile_photo': photo.toMultipart(),
      }),
    ),
  );

  /// Uploads one picture (multipart). Each step is saved straight away, so a
  /// user who leaves halfway does not lose what they already uploaded.
  Future<AppUser> uploadDocument(
    ProfileDocument document,
    PickedPhoto photo,
  ) async {
    final form = FormData.fromMap({document.field: photo.toMultipart()});
    return AppUser.fromJson(await _api.patch('/profile/', data: form));
  }

  /// Bank or wallet for passengers to pay to. Empty texts remove the account.
  Future<AppUser> savePaymentDetails({
    required String bankName,
    required String accountTitle,
    required String accountNumber,
    PickedPhoto? qr,
    bool removeQr = false,
  }) async => AppUser.fromJson(
    await _api.patch(
      '/profile/',
      data: FormData.fromMap({
        'bank_name': bankName,
        'account_title': accountTitle,
        'account_number': accountNumber,
        if (qr != null) 'account_qr': qr.toMultipart(),
        if (removeQr) 'remove_account_qr': 'true',
      }),
    ),
  );

  /// Sends gender, phone and CNIC pictures for admin review.
  Future<AppUser> submitProfile() async =>
      AppUser.fromJson(await _api.post('/profile/submit/'));

  /// Sends the driving license pictures for admin review.
  Future<AppUser> submitDriver() async =>
      AppUser.fromJson(await _api.post('/profile/submit-driver/'));
}
