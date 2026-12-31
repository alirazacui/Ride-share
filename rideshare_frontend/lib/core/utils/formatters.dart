import '../i18n/app_language.dart';

import 'package:intl/intl.dart';

abstract final class Formatters {
  static final _money = NumberFormat.decimalPattern('en_PK');

  /// 1250 -> "Rs. 1,250"
  static String rupees(int amount) => 'Rs. ${_money.format(amount)}';

  /// "Today", "Tomorrow" or "Mon, 14 Dec".
  static String day(DateTime date, {DateTime? now}) {
    now ??= DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(date.year, date.month, date.day);
    final diff = target.difference(today).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Tomorrow';
    return DateFormat('EEE, d MMM').format(date);
  }

  /// "8:30 AM"
  /// Same clock text for a time without a date.
  static String clock(int hour, int minute) =>
      time(DateTime(2024, 1, 1, hour, minute));

  static String time(DateTime date) {
    final text = DateFormat('h:mm a', 'en_US').format(date);
    // Keeps "8:30 PM" in this order between Urdu words.
    return AppLanguage.isUrdu ? '\u2066$text\u2069' : text;
  }

  /// "Today, 8:30 AM"
  static String dayTime(DateTime date, {DateTime? now}) =>
      '${day(date, now: now)}, ${time(date)}';

  /// Countdown for rides leaving within 2 hours, otherwise null.
  /// "Departs in 25 mins", "Departs in 1 h 10 min".
  static String? departsIn(DateTime departure, {DateTime? now}) {
    final minutes = departure.difference(now ?? DateTime.now()).inMinutes;
    if (minutes < 0 || minutes >= 120) return null;
    if (minutes < 1) return 'Departing now';
    if (minutes < 60) {
      return 'Departs in $minutes min${minutes == 1 ? '' : 's'}';
    }
    final rest = minutes % 60;
    return 'Departs in 1 h${rest > 0 ? ' $rest min' : ''}';
  }

  /// 35 -> "35 min", 95 -> "1 h 35 min"
  static String duration(int minutes) {
    if (minutes < 60) return '$minutes min';
    final rest = minutes % 60;
    return '${minutes ~/ 60} h${rest > 0 ? ' $rest min' : ''}';
  }

  /// 12.3456 -> "12.3 km"
  static String km(double km) => '${km.toStringAsFixed(km < 10 ? 1 : 0)} km';
}
