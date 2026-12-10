import 'package:latlong2/latlong.dart';

import '../../../core/config/api_config.dart';

double? _num(Object? v) => v == null ? null : double.tryParse('$v');

class BookingPoint {
  const BookingPoint({required this.name, this.position, this.kmFromStart});

  final String name;
  final LatLng? position;
  final double? kmFromStart;

  factory BookingPoint.fromJson(Map<String, dynamic> json) {
    final lat = _num(json['latitude']), lng = _num(json['longitude']);
    return BookingPoint(
      name: json['name'] as String? ?? '',
      position: lat == null || lng == null ? null : LatLng(lat, lng),
      kmFromStart: _num(json['km_from_start']),
    );
  }
}

/// The other person on a booking (driver for passengers, passenger for drivers).
class BookingPerson {
  const BookingPerson({
    required this.id,
    required this.fullName,
    this.phone,
    this.photoUrl,
  });

  final int id;
  final String fullName;

  /// Only shared once the booking is accepted.
  final String? phone;
  final String? photoUrl;

  factory BookingPerson.fromJson(Map<String, dynamic> json) {
    final photo = json['profile_photo'] as String?;
    return BookingPerson(
      id: json['id'] as int,
      fullName: json['full_name'] as String? ?? '',
      phone: json['phone'] as String?,
      photoUrl: photo == null || photo.isEmpty
          ? null
          : (photo.startsWith('http') ? photo : '${ApiConfig.serverUrl}$photo'),
    );
  }
}

class FareOfferEntry {
  const FareOfferEntry({
    required this.madeBy,
    required this.farePerSeat,
    required this.at,
  });

  /// PASSENGER or DRIVER.
  final String madeBy;
  final int farePerSeat;
  final DateTime at;
}

class Booking {
  const Booking({
    required this.id,
    required this.tripId,
    required this.routeName,
    required this.departureTime,
    required this.isNegotiable,
    required this.other,
    required this.pickup,
    required this.dropoff,
    required this.seats,
    required this.maleSeats,
    required this.femaleSeats,
    required this.listedFarePerSeat,
    required this.farePerSeat,
    required this.totalFare,
    required this.status,
    required this.offers,
    required this.offersLeft,
    required this.specialRequest,
    this.waitingFor,
    this.rejectionReason,
  });

  final int id;
  final int tripId;
  final String routeName;
  final DateTime departureTime;
  final bool isNegotiable;

  /// Driver (passenger's view) or passenger (driver's view).
  final BookingPerson other;
  final BookingPoint pickup;
  final BookingPoint dropoff;
  final int seats;
  final int maleSeats;
  final int femaleSeats;
  final int listedFarePerSeat;
  final int farePerSeat;
  final int totalFare;

  /// REQUESTED, ACCEPTED, REJECTED, CANCELLED, EXPIRED, IN_PROGRESS, COMPLETED.
  final String status;

  /// DRIVER or PASSENGER while a request is pending; null otherwise.
  final String? waitingFor;
  final List<FareOfferEntry> offers;
  final int offersLeft;
  final String specialRequest;
  final String? rejectionReason;

  bool get isPending => status == 'REQUESTED';
  bool get hasOffer => farePerSeat != listedFarePerSeat || offers.isNotEmpty;

  factory Booking.fromJson(
    Map<String, dynamic> json, {
    required bool asDriver,
  }) {
    final trip = json['trip'] as Map<String, dynamic>;
    final other =
        (asDriver ? json['passenger'] : json['driver']) as Map<String, dynamic>;
    final reason = json['rejection_reason'] as String?;
    return Booking(
      id: json['id'] as int,
      tripId: trip['id'] as int,
      routeName: trip['route_name'] as String? ?? '',
      departureTime: DateTime.parse(trip['departure_time'] as String).toLocal(),
      isNegotiable: trip['is_negotiable'] as bool? ?? false,
      other: BookingPerson.fromJson(other),
      pickup: BookingPoint.fromJson(json['pickup'] as Map<String, dynamic>),
      dropoff: BookingPoint.fromJson(json['dropoff'] as Map<String, dynamic>),
      seats: json['number_of_seats'] as int,
      maleSeats: json['male_seats'] as int? ?? 0,
      femaleSeats: json['female_seats'] as int? ?? 0,
      listedFarePerSeat: json['listed_fare_per_seat'] as int? ?? 0,
      farePerSeat: json['fare_per_seat'] as int,
      totalFare: json['total_fare'] as int,
      status: json['status'] as String,
      waitingFor: json['waiting_for'] as String?,
      offers: [
        for (final o in json['offers'] as List? ?? const [])
          FareOfferEntry(
            madeBy: (o as Map<String, dynamic>)['made_by'] as String,
            farePerSeat: o['fare_per_seat'] as int,
            at: DateTime.parse(o['created_at'] as String).toLocal(),
          ),
      ],
      offersLeft: json['offers_left'] as int? ?? 0,
      specialRequest: json['special_request'] as String? ?? '',
      rejectionReason: reason == null || reason.isEmpty ? null : reason,
    );
  }
}
