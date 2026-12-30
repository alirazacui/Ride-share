import '../../../core/config/api_config.dart';

/// Vehicle types and their seat rules (must match the backend).
enum VehicleType {
  bike('TW', 'Bike', minSeats: 2, maxSeats: 2),
  car('FW', 'Car', minSeats: 2, maxSeats: 7),
  van('VAN', 'Van', minSeats: 6, maxSeats: 15),
  bus('BUS', 'Bus / coaster', minSeats: 15, maxSeats: 60);

  const VehicleType(
    this.code,
    this.label, {
    required this.minSeats,
    required this.maxSeats,
  });

  final String code;
  final String label;

  /// Total seats including the driver.
  final int minSeats;
  final int maxSeats;

  static VehicleType fromCode(String code) =>
      values.firstWhere((t) => t.code == code, orElse: () => VehicleType.car);
}

const fuelTypes = {
  'PETROL': 'Petrol',
  'DIESEL': 'Diesel',
  'CNG': 'CNG',
  'HYBRID': 'Hybrid',
  'ELECTRIC': 'Electric',
};

class Vehicle {
  const Vehicle({
    required this.id,
    required this.company,
    required this.modelName,
    required this.plateNumber,
    required this.type,
    required this.seats,
    required this.passengerSeats,
    required this.fuelType,
    required this.hasAc,
    required this.status,
    this.modelYear,
    this.color,
    this.frontImage,
    this.backImage,
    this.papersImage,
    this.rejectionReason,
  });

  final int id;
  final String company;
  final String modelName;
  final int? modelYear;
  final String? color;
  final String plateNumber;
  final VehicleType type;
  final int seats;
  final int passengerSeats;
  final String fuelType;
  final bool hasAc;

  /// PENDING, VERIFIED or REJECTED (admin check).
  final String status;
  final String? frontImage;
  final String? backImage;
  final String? papersImage;
  final String? rejectionReason;

  bool get isVerified => status == 'VERIFIED';

  String get title =>
      [company, modelName, if (modelYear != null) '$modelYear'].join(' ');

  factory Vehicle.fromJson(Map<String, dynamic> json) {
    String? url(String key) {
      final image = json[key] as String?;
      if (image == null || image.isEmpty) return null;
      return image.startsWith('http') ? image : '${ApiConfig.serverUrl}$image';
    }

    return Vehicle(
      id: json['id'] as int,
      company: json['company'] as String? ?? '',
      modelName: json['model_name'] as String? ?? '',
      modelYear: json['model_year'] as int?,
      color: json['color'] as String?,
      plateNumber: json['plate_number'] as String? ?? '',
      type: VehicleType.fromCode(json['vehicle_type'] as String? ?? 'FW'),
      seats: json['seats'] as int? ?? 2,
      passengerSeats: json['passenger_seats'] as int? ?? 1,
      fuelType: json['fuel_type'] as String? ?? 'PETROL',
      hasAc: json['has_ac'] as bool? ?? false,
      status: json['status'] as String? ?? 'PENDING',
      frontImage: url('front_image'),
      backImage: url('back_image'),
      papersImage: url('registration_image'),
      rejectionReason: (json['rejection_reason'] as String?)?.isEmpty ?? true
          ? null
          : json['rejection_reason'] as String,
    );
  }
}
