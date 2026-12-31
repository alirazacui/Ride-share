import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

/// Search filters for GET /rides/browse/ (everything optional).
class RideQuery {
  const RideQuery({
    this.pickupText = '',
    this.dropoffText = '',
    this.pickupPoint,
    this.date,
    this.seats = 1,
    this.womenOnly = false,
    this.menOnly = false,
    this.acOnly = false,
    this.negotiableOnly = false,
  });

  final String pickupText;
  final String dropoffText;

  /// Set when the user taps "use my location" for pickup.
  final LatLng? pickupPoint;
  final DateTime? date;
  final int seats;
  final bool womenOnly;
  final bool menOnly;
  final bool acOnly;
  final bool negotiableOnly;

  bool get hasRoute =>
      pickupText.isNotEmpty || dropoffText.isNotEmpty || pickupPoint != null;

  bool get hasPreferences => womenOnly || menOnly || acOnly || negotiableOnly;

  RideQuery copyWith({
    String? pickupText,
    String? dropoffText,
    LatLng? Function()? pickupPoint,
    DateTime? Function()? date,
    int? seats,
    bool? womenOnly,
    bool? menOnly,
    bool? acOnly,
    bool? negotiableOnly,
  }) => RideQuery(
    pickupText: pickupText ?? this.pickupText,
    dropoffText: dropoffText ?? this.dropoffText,
    pickupPoint: pickupPoint != null ? pickupPoint() : this.pickupPoint,
    date: date != null ? date() : this.date,
    seats: seats ?? this.seats,
    womenOnly: womenOnly ?? this.womenOnly,
    menOnly: menOnly ?? this.menOnly,
    acOnly: acOnly ?? this.acOnly,
    negotiableOnly: negotiableOnly ?? this.negotiableOnly,
  );

  /// Same route/date/seats, no preference chips.
  RideQuery withoutPreferences() => RideQuery(
    pickupText: pickupText,
    dropoffText: dropoffText,
    pickupPoint: pickupPoint,
    date: date,
    seats: seats,
  );

  Map<String, dynamic> toParams() => {
    if (pickupPoint != null) ...{
      'from_lat': pickupPoint!.latitude.toStringAsFixed(6),
      'from_lng': pickupPoint!.longitude.toStringAsFixed(6),
    } else if (pickupText.isNotEmpty)
      'from_q': pickupText,
    if (dropoffText.isNotEmpty) 'to_q': dropoffText,
    if (date != null) 'date': DateFormat('yyyy-MM-dd', 'en_US').format(date!),
    if (seats > 1) 'seats': '$seats',
    if (womenOnly) 'gender_preference': 'FEMALE_ONLY',
    if (menOnly) 'gender_preference': 'MALE_ONLY',
    if (acOnly) 'ac': 'true',
    if (negotiableOnly) 'negotiable': 'true',
  };
}
