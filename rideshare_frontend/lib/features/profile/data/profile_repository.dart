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

  /// Uploads one picture (multipart). Each step is saved straight away, so a
  /// user who leaves halfway does not lose what they already uploaded.
  Future<AppUser> uploadDocument(
    ProfileDocument document,
    PickedPhoto photo,
  ) async {
    final form = FormData.fromMap({document.field: photo.toMultipart()});
    return AppUser.fromJson(await _api.patch('/profile/', data: form));
  }

  /// Sends gender, phone and CNIC pictures for admin review.
  Future<AppUser> submitProfile() async =>
      AppUser.fromJson(await _api.post('/profile/submit/'));

  /// Sends the driving license pictures for admin review.
  Future<AppUser> submitDriver() async =>
      AppUser.fromJson(await _api.post('/profile/submit-driver/'));
}
