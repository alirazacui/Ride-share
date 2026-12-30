import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_text.dart';

/// Small coloured label for the state of a booking or a ride.
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.label, required this.color});

  /// [waitingForMe] = this user must reply to the request next.
  factory StatusPill.booking(String status, {bool waitingForMe = false}) {
    final (label, color) = switch (status) {
      'REQUESTED' when waitingForMe => ('Reply needed', AppColors.tertiary),
      'REQUESTED' => ('Waiting for reply', AppColors.onSurfaceVariant),
      'ACCEPTED' => ('Confirmed', AppColors.secondary),
      'IN_PROGRESS' => ('On board', AppColors.primaryDeep),
      'COMPLETED' => ('Completed', AppColors.onSurfaceVariant),
      'REJECTED' => ('Rejected', AppColors.error),
      'EXPIRED' => ('Expired', AppColors.outline),
      _ => ('Cancelled', AppColors.error),
    };
    return StatusPill(label: label, color: color);
  }

  factory StatusPill.ride(String status) {
    final (label, color) = switch (status) {
      'SCHEDULED' => ('Scheduled', AppColors.secondary),
      'IN_PROGRESS' => ('On the way', AppColors.primaryDeep),
      'COMPLETED' => ('Completed', AppColors.onSurfaceVariant),
      _ => ('Cancelled', AppColors.error),
    };
    return StatusPill(label: label, color: color);
  }

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(label, style: AppText.labelSm.copyWith(color: color)),
  );
}
