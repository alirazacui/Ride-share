import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import 'sos_screen.dart';

/// The red SOS pill, the same everywhere it appears.
class SosButton extends StatelessWidget {
  const SosButton({super.key});

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.errorContainer,
    borderRadius: BorderRadius.circular(99),
    child: InkWell(
      borderRadius: BorderRadius.circular(99),
      onTap: () => SosScreen.open(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.emergency_outlined,
              size: 18,
              color: AppColors.onErrorContainer,
            ),
            const SizedBox(width: 4),
            Text(
              'SOS',
              style: AppText.labelSm.copyWith(
                color: AppColors.onErrorContainer,
                letterSpacing: 1,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
