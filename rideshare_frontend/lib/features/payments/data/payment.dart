import '../../../core/config/api_config.dart';

String? _url(Object? value) => value is! String || value.isEmpty
    ? null
    : (value.startsWith('http') ? value : '${ApiConfig.serverUrl}$value');

DateTime? _date(Object? value) =>
    value is String ? DateTime.parse(value).toLocal() : null;

String methodLabel(String method) => switch (method) {
  'CASH' => 'Cash',
  'BANK' => 'Bank or wallet',
  _ => '',
};

/// Where the passenger sends the money.
class PayTo {
  const PayTo({
    this.bankName = '',
    this.accountTitle = '',
    this.accountNumber = '',
    this.qrUrl,
  });

  final String bankName;
  final String accountTitle;
  final String accountNumber;
  final String? qrUrl;

  factory PayTo.fromJson(Map<String, dynamic> json) => PayTo(
    bankName: json['bank_name'] as String? ?? '',
    accountTitle: json['account_title'] as String? ?? '',
    accountNumber: json['account_number'] as String? ?? '',
    qrUrl: _url(json['account_qr']),
  );
}

/// The fare of one finished booking. Its state is `Booking.paymentStatus`.
class Payment {
  const Payment({
    required this.id,
    required this.amount,
    this.method = '',
    this.receiptUrl,
    this.settledAt,
    this.payTo,
  });

  final int id;
  final int amount;

  /// CASH, BANK, or empty until the passenger chose.
  final String method;
  final String? receiptUrl;
  final DateTime? settledAt;

  /// Only while the passenger still has to pay, and only if the driver added it.
  final PayTo? payTo;

  factory Payment.fromJson(Map<String, dynamic> json) => Payment(
    id: json['id'] as int,
    amount: json['amount'] as int,
    method: json['method'] as String? ?? '',
    receiptUrl: _url(json['receipt']),
    settledAt: _date(json['settled_at']),
    payTo: json['pay_to'] == null
        ? null
        : PayTo.fromJson(json['pay_to'] as Map<String, dynamic>),
  );
}

/// Totals of My earnings / My spending. Only money both people confirmed.
class MoneySummary {
  const MoneySummary({
    required this.total,
    required this.rides,
    required this.today,
    required this.thisMonth,
    required this.cash,
    required this.bank,
    required this.waiting,
    required this.months,
  });

  final int total;
  final int rides;
  final int today;
  final int thisMonth;
  final int cash;
  final int bank;

  /// Not confirmed by both yet, so not part of [total].
  final int waiting;

  /// The last six months, oldest first.
  final List<(DateTime, int)> months;

  factory MoneySummary.fromJson(Map<String, dynamic> json) => MoneySummary(
    total: json['total'] as int,
    rides: json['rides'] as int,
    today: json['today'] as int,
    thisMonth: json['this_month'] as int,
    cash: json['cash'] as int,
    bank: json['bank'] as int,
    waiting: json['waiting'] as int,
    months: [
      for (final m in json['months'] as List)
        (
          DateTime.parse((m as Map<String, dynamic>)['month'] as String),
          m['amount'] as int,
        ),
    ],
  );
}

/// One payment in the My earnings / My spending list.
class PaymentLine {
  const PaymentLine({
    required this.bookingId,
    required this.amount,
    required this.method,
    required this.status,
    required this.routeName,
    required this.other,
    required this.rideTime,
  });

  final int bookingId;
  final int amount;
  final String method;
  final String status;
  final String routeName;
  final String other;
  final DateTime rideTime;

  factory PaymentLine.fromJson(Map<String, dynamic> json) => PaymentLine(
    bookingId: json['booking'] as int,
    amount: json['amount'] as int,
    method: json['method'] as String? ?? '',
    status: json['status'] as String,
    routeName: json['route_name'] as String? ?? '',
    other: json['other'] as String? ?? '',
    rideTime: _date(json['ride_time'])!,
  );
}
