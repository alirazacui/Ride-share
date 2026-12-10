import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';

/// Bookings and offered rides — built in the next step.
class MyRidesTab extends StatelessWidget {
  const MyRidesTab({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        title: const Text('My Rides', style: AppText.headlineSm),
        backgroundColor: AppColors.surface,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.commute_outlined,
                size: 56,
                color: AppColors.outline,
              ),
              const SizedBox(height: 12),
              const Text('No rides yet', style: AppText.labelLg),
              const SizedBox(height: 6),
              Text(
                'Rides you book and rides you offer will show up here.',
                textAlign: TextAlign.center,
                style: AppText.bodyMd.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
