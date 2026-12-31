import 'package:latlong2/latlong.dart';

import '../../../core/config/api_config.dart';
import '../../payments/data/payment.dart';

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
    this.rating = 0,
    this.ratingCount = 0,
  });

  final int id;
  final String fullName;

  /// Only shared once the booking is accepted.
  final String? phone;
  final String? photoUrl;

  /// Average stars in their role on this booking.
  final double rating;
  final int ratingCount;

  factory BookingPerson.fromJson(
    Map<String, dynamic> json, {
    required bool isDriver,
  }) {
    final role = isDriver ? 'driver' : 'passenger';
    final photo = json['profile_photo'] as String?;
    return BookingPerson(
      id: json['id'] as int,
      fullName: json['full_name'] as String? ?? '',
      phone: json['phone'] as String?,
      photoUrl: photo == null || photo.isEmpty
          ? null
          : (photo.startsWith('http') ? photo : '${ApiConfig.serverUrl}$photo'),
      rating: _num(json['${role}_rating']) ?? 0,
      ratingCount: json['${role}_rating_count'] as int? ?? 0,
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

/// One-time code the passenger reads out to the driver at pickup.
class PickupCode {
  const PickupCode({required this.code, required this.expiresAt});

  final String code;
  final DateTime expiresAt;

  factory PickupCode.fromJson(Map<String, dynamic> json) => PickupCode(
    code: json['code'] as String,
    expiresAt: DateTime.parse(json['expires_at'] as String).toLocal(),
  );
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
    this.minFare = 30,
    this.tripStatus = 'SCHEDULED',
    this.waitingFor,
    this.rejectionReason,
    this.canRate = false,
    this.myScore,
    this.myComment = '',
    this.payment,
    this.paymentStatus = 'PENDING',
    this.canChat = false,
    this.unreadMessages = 0,
    this.canReport = false,
    this.cancelPauseHours = 0,
    this.canUndoDrop = false,
  });

  /// "Arrived" can still be taken back.
  final bool canUndoDrop;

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

  /// Lowest fare per seat that can be offered.
  final int minFare;
  final String specialRequest;
  final String? rejectionReason;

  /// The ride is finished and this user has not rated the other person yet.
  final bool canRate;

  /// Stars and comment this user gave; null until then.
  final int? myScore;
  final String myComment;

  /// Null until the ride is completed.
  final Payment? payment;

  /// PENDING, PASSENGER_CONFIRMED, NOT_RECEIVED, IN_REVIEW, COMPLETED, UNPAID.
  final String paymentStatus;

  /// The chat with [other] is open for writing.
  final bool canChat;
  final int unreadMessages;

  /// A problem with this ride can still be reported.
  final bool canReport;

  /// Cancelling now would stop the passenger from booking this long.
  final int cancelPauseHours;

  /// The passenger still has to pay, or to check a payment that did not arrive.
  bool get mustPay =>
      payment != null &&
      (paymentStatus == 'PENDING' || paymentStatus == 'NOT_RECEIVED');

  /// The passenger says paid; the driver has to answer.
  bool get driverMustConfirm =>
      payment != null && paymentStatus == 'PASSENGER_CONFIRMED';

  /// SCHEDULED, IN_PROGRESS, COMPLETED or CANCELLED.
  final String tripStatus;

  /// Pickup codes work from 30 minutes before departure (same rule as the
  /// backend) until the ride is over.
  DateTime get pickupOpensAt =>
      departureTime.subtract(const Duration(minutes: 30));
  bool get pickupOpen =>
      status == 'ACCEPTED' &&
      (tripStatus == 'IN_PROGRESS' || !DateTime.now().isBefore(pickupOpensAt));

  /// The live map is open (same rule as the backend).
  bool get isLive => status == 'IN_PROGRESS' || pickupOpen;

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
    final rated = json['my_rating'] as Map<String, dynamic>?;
    return Booking(
      id: json['id'] as int,
      tripId: trip['id'] as int,
      routeName: trip['route_name'] as String? ?? '',
      departureTime: DateTime.parse(trip['departure_time'] as String).toLocal(),
      isNegotiable: trip['is_negotiable'] as bool? ?? false,
      other: BookingPerson.fromJson(other, isDriver: !asDriver),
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
      tripStatus: trip['status'] as String? ?? 'SCHEDULED',
      minFare: json['min_fare'] as int? ?? 30,
      specialRequest: json['special_request'] as String? ?? '',
      rejectionReason: reason == null || reason.isEmpty ? null : reason,
      canRate: json['can_rate'] as bool? ?? false,
      myScore: rated?['score'] as int?,
      myComment: rated?['comment'] as String? ?? '',
      payment: json['payment'] == null
          ? null
          : Payment.fromJson(json['payment'] as Map<String, dynamic>),
      paymentStatus: json['payment_status'] as String? ?? 'PENDING',
      canChat: json['can_chat'] as bool? ?? false,
      unreadMessages: json['unread_messages'] as int? ?? 0,
      canReport: json['can_report'] as bool? ?? false,
      cancelPauseHours: json['cancel_pause_hours'] as int? ?? 0,
      canUndoDrop: json['can_undo_drop'] as bool? ?? false,
    );
  }
}
