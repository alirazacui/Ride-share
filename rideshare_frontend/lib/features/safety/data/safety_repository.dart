import 'package:geolocator/geolocator.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

class EmergencyContact {
  const EmergencyContact({
    required this.name,
    required this.relation,
    required this.phone,
    required this.email,
  });

  final String name;
  final String relation;
  final String phone;
  final String email;

  factory EmergencyContact.fromJson(Map<String, dynamic> json) =>
      EmergencyContact(
        name: json['name'] as String? ?? '',
        relation: json['relation'] as String? ?? '',
        phone: json['phone'] as String? ?? '',
        email: json['email'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
    'name': name,
    'relation': relation,
    'phone': phone,
    'email': email,
  };
}

class SosIncident {
  const SosIncident({
    required this.id,
    required this.status,
    required this.hasLocation,
    required this.contactEmailed,
    required this.contactName,
    required this.contactPhone,
    required this.createdAt,
    this.shareUrl = '',
    this.problem = '',
  });

  final int id;

  /// Page where anyone with the link can follow this emergency.
  final String shareUrl;

  /// DRIVER, PASSENGER, OUTSIDE, ACCIDENT, HEALTH or empty.
  final String problem;

  /// OPEN, ACKNOWLEDGED, RESOLVED or CANCELLED.
  final String status;
  final bool hasLocation;
  final bool contactEmailed;
  final String contactName;
  final String contactPhone;
  final DateTime createdAt;

  bool get isBeingHandled => status == 'ACKNOWLEDGED';

  factory SosIncident.fromJson(Map<String, dynamic> json) => SosIncident(
    id: json['id'] as int,
    status: json['status'] as String,
    hasLocation: json['latitude'] != null,
    contactEmailed: json['contact_emailed'] as bool? ?? false,
    contactName: json['contact_name'] as String? ?? '',
    contactPhone: json['contact_phone'] as String? ?? '',
    createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
    shareUrl: json['share_url'] as String? ?? '',
    problem: json['problem'] as String? ?? '',
  );
}

class SafetyRepository {
  SafetyRepository(this._api);

  final ApiClient _api;

  /// null when the user has not added one yet.
  Future<EmergencyContact?> contact() => _orNull(
    'no_contact',
    () async =>
        EmergencyContact.fromJson(await _api.get('/emergency-contact/')),
  );

  Future<EmergencyContact> saveContact(EmergencyContact contact) async =>
      EmergencyContact.fromJson(
        await _api.put('/emergency-contact/', data: contact.toJson()),
      );

  /// The emergency that is still open, if any.
  Future<SosIncident?> activeSos() => _orNull(
    'no_active_sos',
    () async => SosIncident.fromJson(await _api.get('/sos/active/')),
  );

  Future<SosIncident> sendSos(Position? position, {String device = ''}) async =>
      SosIncident.fromJson(
        await _api.post(
          '/sos/',
          data: {..._location(position), 'device': device},
        ),
      );

  Future<SosIncident> updateLocation(int id, Position position) async =>
      SosIncident.fromJson(
        await _api.post('/sos/$id/location/', data: _location(position)),
      );

  /// Who or what is the problem? Only the admins see the answer.
  Future<SosIncident> setProblem(int id, String problem) async =>
      SosIncident.fromJson(
        await _api.post('/sos/$id/problem/', data: {'problem': problem}),
      );

  Future<void> markSafe(int id) => _api.post('/sos/$id/mark-safe/');

  static Map<String, dynamic> _location(Position? p) => p == null
      ? const {}
      : {
          'latitude': p.latitude.toStringAsFixed(6),
          'longitude': p.longitude.toStringAsFixed(6),
          'accuracy_m': p.accuracy.round(),
        };

  static Future<T?> _orNull<T>(String code, Future<T> Function() call) async {
    try {
      return await call();
    } on ApiException catch (e) {
      if (e.code == code) return null;
      rethrow;
    }
  }
}
