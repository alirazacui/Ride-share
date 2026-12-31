import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/open_screen.dart';
import '../../auth/auth_controller.dart';
import '../../auth/data/app_user.dart';
import '../../profile/presentation/profile_status_banner.dart';
import '../../vehicles/data/vehicles_repository.dart';
import '../../vehicles/presentation/add_vehicle_screen.dart';
import '../data/ride.dart';
import 'create/route_map_screen.dart';

/// "Book" checkpoint: explains what is missing before a user can book
/// (booking needs an admin-verified profile).
Future<void> openBooking(BuildContext context, Ride ride) async {
  final user = context.read<AuthController>().user;
  if (user == null) return showNote(context, ApiException.offline);
  if (user.canBook) return;

  final (title, message, action) = switch (user.status) {
    'PENDING' => (
      'Documents under review',
      'You can book as soon as an admin verifies your CNIC — usually within 24 hours.',
      null,
    ),
    'REJECTED' => (
      'Your documents need attention',
      user.rejectionReason ?? 'Please upload your CNIC pictures again.',
      'Fix now',
    ),
    _ => (
      'Complete your profile to book',
      'For everyone\'s safety we need your gender, mobile number and CNIC '
          'pictures before your first ride. It takes about 2 minutes.',
      'Complete profile',
    ),
  };
  final go = await _showGateSheet(
    context,
    icon: Icons.verified_user_outlined,
    title: title,
    message: message,
    actionLabel: action,
  );
  if (go == true && context.mounted) {
    await ProfileStatusBanner.openWizard(context);
  }
}

/// "Offer ride" checkpoint: needs verified CNIC + license + a verified vehicle.
Future<void> openOfferRide(BuildContext context) async {
  final auth = context.read<AuthController>();
  final user = auth.user;
  if (user == null) return showNote(context, ApiException.offline);
  final vehicles = context.read<VehiclesRepository>();

  var vehicle = VehicleState.none;
  if (user.driverStatus == 'PENDING' || user.driverStatus == 'VERIFIED') {
    try {
      vehicle = await vehicles.myVehicleState();
    } catch (_) {
      // Shown as "not added" — the sheet still explains what to do.
    }
  }
  if (!context.mounted) return;

  // CNIC + license verified: go straight to the map. The vehicle is chosen
  // (or added on the spot) on the details step.
  if (user.canOfferRides) {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: RouteMapScreen.routeName),
        builder: (_) => const RouteMapScreen(),
      ),
    );
    return;
  }

  final result = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _BecomeDriverSheet(user: user, vehicle: vehicle),
  );
  if (!context.mounted) return;
  if (result == 'wizard') {
    await ProfileStatusBanner.openWizard(context);
  } else if (result == 'vehicle') {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: AddVehicleScreen.routeName),
        builder: (_) => const AddVehicleScreen(),
      ),
    );
  }
}

Future<bool?> _showGateSheet(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String message,
  String? actionLabel,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _RoundIcon(icon),
            const SizedBox(height: 16),
            Text(title, style: AppText.headlineSm, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppText.bodyMd.copyWith(
                color: AppColors.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 24),
            if (actionLabel != null)
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(actionLabel),
              )
            else
              OutlinedButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('OK'),
              ),
          ],
        ),
      ),
    ),
  );
}

enum _ItemState { done, pending, todo }

class _BecomeDriverSheet extends StatelessWidget {
  const _BecomeDriverSheet({required this.user, required this.vehicle});

  final AppUser user;
  final VehicleState vehicle;

  _ItemState get _cnic => switch (user.status) {
    'VERIFIED' => _ItemState.done,
    'PENDING' => _ItemState.pending,
    _ => _ItemState.todo,
  };

  _ItemState get _license => switch (user.driverStatus) {
    'VERIFIED' => _ItemState.done,
    'PENDING' => _ItemState.pending,
    _ => _ItemState.todo,
  };

  _ItemState get _vehicle => switch (vehicle) {
    VehicleState.verified => _ItemState.done,
    VehicleState.pending => _ItemState.pending,
    VehicleState.none => _ItemState.todo,
  };

  @override
  Widget build(BuildContext context) {
    // The next thing the user can actually do.
    final needsWizard = _cnic == _ItemState.todo || _license == _ItemState.todo;
    final canAddVehicle = !needsWizard && _vehicle == _ItemState.todo;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(child: _RoundIcon(Icons.directions_car_outlined)),
            const SizedBox(height: 16),
            const Text(
              'Become a driver',
              style: AppText.headlineSm,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'Share your daily route and cover your petrol costs. '
              'Three quick checks first:',
              textAlign: TextAlign.center,
              style: AppText.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            _ChecklistItem(
              title: 'CNIC verified',
              subtitle: 'Front and back pictures of your CNIC',
              state: _cnic,
            ),
            _ChecklistItem(
              title: 'Driving license',
              subtitle: 'Front and back pictures of your license',
              state: _license,
            ),
            _ChecklistItem(
              title: 'Vehicle & papers',
              subtitle: 'Vehicle photos and registration papers',
              state: _vehicle,
            ),
            const SizedBox(height: 20),
            if (needsWizard)
              FilledButton(
                onPressed: () => Navigator.pop(context, 'wizard'),
                child: Text(
                  _cnic == _ItemState.todo
                      ? 'Add CNIC & license'
                      : 'Add driving license',
                ),
              )
            else if (canAddVehicle)
              FilledButton(
                onPressed: () => Navigator.pop(context, 'vehicle'),
                child: const Text('Add your vehicle'),
              )
            else
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('OK, waiting for approval'),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChecklistItem extends StatelessWidget {
  const _ChecklistItem({
    required this.title,
    required this.subtitle,
    required this.state,
  });

  final String title;
  final String subtitle;
  final _ItemState state;

  @override
  Widget build(BuildContext context) {
    final (icon, color, label) = switch (state) {
      _ItemState.done => (Icons.check_circle, AppColors.secondary, 'Done'),
      _ItemState.pending => (
        Icons.hourglass_top_rounded,
        AppColors.tertiary,
        'In review',
      ),
      _ItemState.todo => (
        Icons.radio_button_unchecked,
        AppColors.outline,
        'To do',
      ),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppText.labelLg),
                Text(subtitle, style: AppText.bodySm),
              ],
            ),
          ),
          Text(label, style: AppText.labelSm.copyWith(color: color)),
        ],
      ),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 64,
      height: 64,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.secondaryContainer,
      ),
      child: Icon(icon, size: 32, color: AppColors.primaryDeep),
    );
  }
}
