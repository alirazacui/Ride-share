import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/photo_picker.dart';
import 'vehicle.dart';

/// Vehicle state needed by the "Offer ride" checkpoint.
enum VehicleState { none, pending, verified }

/// Data for a new vehicle, or for changing one (then null photos stay).
class NewVehicle {
  const NewVehicle({
    required this.type,
    required this.company,
    required this.modelName,
    required this.plateNumber,
    required this.color,
    required this.seats,
    required this.fuelType,
    required this.hasAc,
    this.frontImage,
    this.papersImage,
    this.modelYear,
    this.backImage,
  });

  final VehicleType type;
  final String company;
  final String modelName;
  final int? modelYear;
  final String plateNumber;
  final String color;
  final int seats;
  final String fuelType;
  final bool hasAc;
  final PickedPhoto? frontImage;
  final PickedPhoto? papersImage;
  final PickedPhoto? backImage;
}

class VehiclesRepository {
  VehiclesRepository(this._api);

  final ApiClient _api;

  /// The driver's vehicles (empty if they have not added driver details yet).
  Future<List<Vehicle>> myVehicles() async {
    try {
      final data = await _api.get('/vehicles/', query: {'page_size': '50'});
      return [
        for (final v in data['results'] as List)
          Vehicle.fromJson(v as Map<String, dynamic>),
      ];
    } on ApiException catch (e) {
      if (e.statusCode == 403) return const [];
      rethrow;
    }
  }

  /// Best state among the user's vehicles (verified > pending > none).
  Future<VehicleState> myVehicleState() async {
    final vehicles = await myVehicles();
    if (vehicles.any((v) => v.isVerified)) return VehicleState.verified;
    if (vehicles.any((v) => v.status == 'PENDING')) return VehicleState.pending;
    return VehicleState.none;
  }

  /// POST /vehicles/ (multipart). The admin verifies it before it can be used.
  Future<Vehicle> create(NewVehicle v) async =>
      Vehicle.fromJson(await _api.post('/vehicles/', data: _form(v)));

  /// Sends only what is different from [old]: the backend checks a vehicle
  /// again when its plate, type, name or main photos are sent.
  Future<Vehicle> update(Vehicle old, NewVehicle v) async => Vehicle.fromJson(
    await _api.patch('/vehicles/${old.id}/', data: _form(v, old: old)),
  );

  Future<void> delete(int id) => _api.delete('/vehicles/$id/');

  static FormData _form(NewVehicle v, {Vehicle? old}) {
    final plate = v.plateNumber.trim().toUpperCase();
    return FormData.fromMap({
      if (v.type != old?.type) 'vehicle_type': v.type.code,
      if (v.company != old?.company) 'company': v.company,
      if (v.modelName != old?.modelName) 'model_name': v.modelName,
      if (v.modelYear != null) 'model_year': '${v.modelYear}',
      if (plate != old?.plateNumber) 'plate_number': plate,
      'color': v.color,
      'seats': '${v.seats}',
      'fuel_type': v.fuelType,
      'has_ac': '${v.hasAc}',
      'front_image': ?v.frontImage?.toMultipart(),
      'registration_image': ?v.papersImage?.toMultipart(),
      'back_image': ?v.backImage?.toMultipart(),
    });
  }
}
