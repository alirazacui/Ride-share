import '../../../core/config/api_config.dart';
import '../../payments/data/payment.dart';

/// The logged-in user, as returned by GET /profile/ and the login endpoint.
class AppUser {
  const AppUser({
    required this.id,
    required this.email,
    required this.firstName,
    required this.fullName,
    required this.status,
    required this.driverStatus,
    required this.canBook,
    required this.canOfferRides,
    required this.missingProfileFields,
    required this.missingDriverFields,
    this.cnic,
    this.phone,
    this.address,
    this.gender,
    this.profilePhoto,
    this.cnicFront,
    this.cnicBack,
    this.licenseFront,
    this.licenseBack,
    this.rejectionReason,
    this.driverRejectionReason,
    this.driverRating = 0,
    this.driverRatingCount = 0,
    this.passengerRating = 0,
    this.passengerRatingCount = 0,
    this.payTo,
    this.personalRecommendations = true,
  });

  final int id;
  final String email;
  final String firstName;
  final String fullName;
  final String? cnic;
  final String? phone;
  final String? address;

  /// MALE or FEMALE (null until the profile is completed).
  final String? gender;

  /// INCOMPLETE, PENDING, VERIFIED, REJECTED or BANNED.
  final String status;

  /// NONE, PENDING, VERIFIED or REJECTED.
  final String driverStatus;
  final bool canBook;
  final bool canOfferRides;
  final List<String> missingProfileFields;
  final List<String> missingDriverFields;

  // Document image URLs (null when not uploaded).
  final String? profilePhoto;
  final String? cnicFront;
  final String? cnicBack;
  final String? licenseFront;
  final String? licenseBack;

  final String? rejectionReason;
  final String? driverRejectionReason;

  final double driverRating;
  final int driverRatingCount;
  final double passengerRating;
  final int passengerRatingCount;

  /// Own bank or wallet details; null when none were added.
  final PayTo? payTo;

  /// Past rides and searches may be used for "Rides for you".
  final bool personalRecommendations;

  /// Profile can still be edited and sent for review.
  bool get canEditProfile => status == 'INCOMPLETE' || status == 'REJECTED';

  /// License pictures can still be edited and sent for review.
  bool get canEditDriver =>
      driverStatus == 'NONE' || driverStatus == 'REJECTED';

  bool get hasLicensePictures => licenseFront != null && licenseBack != null;

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
    id: json['id'] as int,
    email: json['email'] as String,
    firstName: json['first_name'] as String? ?? '',
    fullName:
        json['full_name'] as String? ?? json['first_name'] as String? ?? '',
    cnic: _text(json['cnic']),
    phone: _text(json['phone']),
    address: _text(json['address']),
    gender: _text(json['gender']),
    status: json['status'] as String? ?? 'INCOMPLETE',
    driverStatus: json['driver_status'] as String? ?? 'NONE',
    canBook: json['can_book'] as bool? ?? false,
    canOfferRides: json['can_offer_rides'] as bool? ?? false,
    missingProfileFields: List<String>.from(
      json['missing_profile_fields'] as List? ?? [],
    ),
    missingDriverFields: List<String>.from(
      json['missing_driver_fields'] as List? ?? [],
    ),
    profilePhoto: _url(json['profile_photo']),
    cnicFront: _url(json['cnic_front']),
    cnicBack: _url(json['cnic_back']),
    licenseFront: _url(json['license_front']),
    licenseBack: _url(json['license_back']),
    rejectionReason: _text(json['rejection_reason']),
    driverRejectionReason: _text(json['driver_rejection_reason']),
    driverRating: double.tryParse('${json['driver_rating']}') ?? 0,
    driverRatingCount: json['driver_rating_count'] as int? ?? 0,
    passengerRating: double.tryParse('${json['passenger_rating']}') ?? 0,
    passengerRatingCount: json['passenger_rating_count'] as int? ?? 0,
    personalRecommendations: json['personal_recommendations'] as bool? ?? true,
    payTo:
        _text(json['account_number']) == null &&
            _text(json['account_qr']) == null
        ? null
        : PayTo.fromJson(json),
  );

  static String? _text(Object? value) =>
      value is String && value.isNotEmpty ? value : null;

  /// Media URLs may come back relative ("/media/...") — make them absolute.
  static String? _url(Object? value) {
    final text = _text(value);
    if (text == null) return null;
    return text.startsWith('http') ? text : '${ApiConfig.serverUrl}$text';
  }
}
