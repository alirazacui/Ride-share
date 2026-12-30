import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/open_screen.dart';
import '../../../core/widgets/appear_in.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/route_drive.dart';
import '../../../core/widgets/status_pill.dart';
import '../data/vehicle.dart';
import '../data/vehicles_repository.dart';
import 'add_vehicle_screen.dart';

class MyVehiclesScreen extends StatefulWidget {
  const MyVehiclesScreen({super.key});

  static const routeName = '/my-vehicles';

  @override
  State<MyVehiclesScreen> createState() => _MyVehiclesScreenState();
}

class _MyVehiclesScreenState extends State<MyVehiclesScreen> {
  List<Vehicle>? _vehicles;
  String? _error;

  VehiclesRepository get _repo => context.read<VehiclesRepository>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final vehicles = await _repo.myVehicles();
      if (mounted) {
        setState(() {
          _vehicles = vehicles;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _edit([Vehicle? vehicle]) async {
    final saved = await openScreen<Vehicle>(
      context,
      AddVehicleScreen.routeName,
      AddVehicleScreen(vehicle: vehicle),
    );
    if (saved == null || !mounted) return;
    showNote(
      context,
      saved.isVerified
          ? 'Vehicle saved.'
          : 'Vehicle saved. Our team will check it.',
    );
    await _load();
  }

  Future<void> _delete(Vehicle v) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${v.title}?'),
        content: const Text(
          'You can no longer offer rides with it. Your past rides stay in your '
          'history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep it'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    try {
      await _repo.delete(v.id);
      if (mounted) showNote(context, 'Vehicle deleted.');
    } on ApiException catch (e) {
      if (mounted) showNote(context, e.message);
    }
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final vehicles = _vehicles;
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        title: const Text('My vehicles', style: AppText.headlineSm),
      ),
      floatingActionButton: vehicles == null || vehicles.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _edit,
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('Add vehicle'),
            ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            if (_error != null)
              ErrorBanner(_error!, actionLabel: 'Retry', onAction: _load)
            else if (vehicles == null)
              const Padding(
                padding: EdgeInsets.only(top: 120),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (vehicles.isEmpty)
              EmptyState(
                title: 'No vehicle yet',
                message: 'Add the car or bike you want to offer rides with.',
                action: FilledButton.icon(
                  onPressed: _edit,
                  icon: const Icon(Icons.add),
                  label: const Text('Add vehicle'),
                ),
              )
            else
              for (final (i, v) in vehicles.indexed)
                AppearIn(
                  key: ValueKey(v.id),
                  index: i,
                  child: _VehicleCard(
                    vehicle: v,
                    onEdit: () => _edit(v),
                    onDelete: () => _delete(v),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _VehicleCard extends StatelessWidget {
  const _VehicleCard({
    required this.vehicle,
    required this.onEdit,
    required this.onDelete,
  });

  final Vehicle vehicle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final v = vehicle;
    final (label, color) = switch (v.status) {
      'VERIFIED' => ('Verified', AppColors.secondary),
      'REJECTED' => ('Not accepted', AppColors.error),
      _ => ('In review', AppColors.tertiary),
    };
    const placeholder = ColoredBox(
      color: AppColors.greenTint,
      child: Center(
        child: Icon(
          Icons.directions_car_filled_outlined,
          size: 56,
          color: AppColors.primary,
        ),
      ),
    );
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.surfaceContainer),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 150,
            child: v.frontImage == null
                ? placeholder
                : Image.network(
                    v.frontImage!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => placeholder,
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(v.title, style: AppText.headlineSm)),
                    StatusPill(label: label, color: color),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _Plate(v.plateNumber),
                    Text(
                      [
                        if ((v.color ?? '').isNotEmpty) v.color!,
                        '${v.passengerSeats} passenger seat'
                            '${v.passengerSeats == 1 ? '' : 's'}',
                        fuelTypes[v.fuelType] ?? v.fuelType,
                        if (v.hasAc) 'AC',
                      ].join(' • '),
                      style: AppText.bodySm,
                    ),
                  ],
                ),
                if (v.rejectionReason != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    '${v.rejectionReason}. Edit the vehicle to send it again.',
                    style: AppText.bodySm.copyWith(color: AppColors.error),
                  ),
                ],
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.error,
                      ),
                      onPressed: onDelete,
                      icon: const Icon(Icons.delete_outline, size: 20),
                      label: const Text('Delete'),
                    ),
                    TextButton.icon(
                      onPressed: onEdit,
                      icon: const Icon(Icons.edit_outlined, size: 20),
                      label: const Text('Edit'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The number the way it looks on the car.
class _Plate extends StatelessWidget {
  const _Plate(this.number);

  final String number;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: AppColors.onSurface, width: 1.4),
    ),
    child: Text(number, style: AppText.labelLg.copyWith(letterSpacing: 1.2)),
  );
}
