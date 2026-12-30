import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../data/booking.dart';

/// Passenger: the code to read out to the driver when they meet.
class PickupCodeCard extends StatelessWidget {
  const PickupCodeCard({
    super.key,
    required this.booking,
    required this.code,
    required this.onGetCode,
  });

  final Booking booking;
  final PickupCode? code;

  /// null while a request is running.
  final VoidCallback? onGetCode;

  @override
  Widget build(BuildContext context) {
    final driver = booking.other.fullName.split(' ').first;
    final code = this.code;
    final light = AppText.bodyMd.copyWith(
      color: Colors.white.withValues(alpha: 0.9),
    );
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.primaryDeep,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Pickup code',
            style: AppText.headlineSm.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 4),
          if (!booking.pickupOpen)
            Text(
              'Opens ${Formatters.dayTime(booking.pickupOpensAt)}. When you '
              'meet $driver, get your code here and read it out to start the ride.',
              style: light,
            )
          else if (code == null) ...[
            Text(
              'Met $driver? Check the number plate, then get your code and '
              'read it out. The ride starts when it matches.',
              style: light,
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: AppColors.primaryDeep,
              ),
              onPressed: onGetCode,
              child: const Text('Get pickup code'),
            ),
          ] else ...[
            Text('Read this out to $driver.', style: light),
            const SizedBox(height: 12),
            FittedBox(
              child: Text(
                '${code.code.substring(0, code.code.length ~/ 2)} '
                '${code.code.substring(code.code.length ~/ 2)}',
                semanticsLabel: code.code.split('').join(' '),
                style: AppText.headlineLgMobile.copyWith(
                  fontSize: 52,
                  height: 1.2,
                  letterSpacing: 6,
                  color: AppColors.accent,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Works until ${Formatters.time(code.expiresAt)}. Only share it '
              'once you are at the car.',
              textAlign: TextAlign.center,
              style: AppText.bodySm.copyWith(
                color: Colors.white.withValues(alpha: 0.85),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
