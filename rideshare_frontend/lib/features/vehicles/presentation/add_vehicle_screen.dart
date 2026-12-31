import 'package:flutter/services.dart';

import '../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../core/widgets/brand_bar.dart';
import '../../../core/widgets/intro_card.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/photo_picker.dart';
import '../../../core/widgets/error_banner.dart';
import '../../profile/presentation/document_photo_card.dart';
import '../data/vehicle.dart';
import '../data/vehicles_repository.dart';

/// Add a vehicle, or change [vehicle]: type, details, seats, photos and registration papers.
/// Pops with the created [Vehicle]. The admin verifies it before first use.
class AddVehicleScreen extends StatefulWidget {
  const AddVehicleScreen({super.key, this.vehicle});

  final Vehicle? vehicle;

  static const routeName = '/add-vehicle';

  @override
  State<AddVehicleScreen> createState() => _AddVehicleScreenState();
}

class _AddVehicleScreenState extends State<AddVehicleScreen> {
  final _form = GlobalKey<FormState>();
  final _company = TextEditingController();
  final _model = TextEditingController();
  final _year = TextEditingController();
  final _plate = TextEditingController();
  final _color = TextEditingController();

  VehicleType _type = VehicleType.car;
  int _seats = 5;
  String _fuel = 'PETROL';
  bool _ac = true;
  PickedPhoto? _front;
  PickedPhoto? _papers;
  PickedPhoto? _back;

  bool _saving = false;
  String? _error;
  Map<String, String> _fieldErrors = const {};

  Vehicle? get _old => widget.vehicle;

  @override
  void initState() {
    super.initState();
    final v = _old;
    if (v == null) return;
    _company.text = v.company;
    _model.text = v.modelName;
    _year.text = v.modelYear?.toString() ?? '';
    _plate.text = v.plateNumber;
    _color.text = v.color ?? '';
    _type = v.type;
    _seats = v.seats;
    _fuel = v.fuelType;
    _ac = v.hasAc;
  }

  @override
  void dispose() {
    for (final c in [_company, _model, _year, _plate, _color]) {
      c.dispose();
    }
    super.dispose();
  }

  void _setType(VehicleType type) {
    setState(() {
      _type = type;
      _seats = switch (type) {
        VehicleType.bike => 2,
        VehicleType.car => 5,
        VehicleType.van => 12,
        VehicleType.bus => 30,
      };
      if (type == VehicleType.bike) _ac = false;
    });
  }

  Future<void> _pick(
    void Function(PickedPhoto) assign,
    PhotoSource source,
  ) async {
    try {
      final photo = await context.read<PhotoPicker>().pick(source);
      if (photo != null) setState(() => assign(photo));
    } on PhotoTooLargeException {
      setState(
        () => _error = 'That photo is too large. Please try another one.',
      );
    } catch (_) {
      setState(() => _error = 'Could not open the camera or gallery.');
    }
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _fieldErrors = const {};
    });
    if (!_form.currentState!.validate()) return;
    if (_old == null && (_front == null || _papers == null)) {
      setState(
        () => _error =
            'Please add a photo of the vehicle and of its registration papers.',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final repo = context.read<VehiclesRepository>();
      final data = NewVehicle(
        type: _type,
        company: _company.text.trim(),
        modelName: _model.text.trim(),
        modelYear: int.tryParse(_year.text.trim()),
        plateNumber: _plate.text.trim(),
        color: _color.text.trim(),
        seats: _seats,
        fuelType: _fuel,
        hasAc: _ac,
        frontImage: _front,
        papersImage: _papers,
        backImage: _back,
      );
      final vehicle = _old == null
          ? await repo.create(data)
          : await repo.update(_old!, data);
      if (!mounted) return;
      Navigator.of(context).pop(vehicle);
    } on ApiException catch (e) {
      setState(() {
        _fieldErrors = e.fieldErrors;
        _error = e.message;
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _required(String? v, String what) =>
      (v ?? '').trim().isEmpty ? 'Please enter the $what' : null;

  @override
  Widget build(BuildContext context) {
    final yearNow = DateTime.now().year;
    return Scaffold(
      appBar: BrandBar(
        title: _old == null ? 'Add your vehicle' : 'Edit vehicle',
      ),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              IntroCard(
                icon: Icons.directions_car_rounded,
                around: const [
                  Icons.verified_rounded,
                  Icons.photo_camera_rounded,
                  Icons.local_gas_station_rounded,
                ],
                title: _old == null
                    ? 'Your car, your route'
                    : 'Keep it correct',
                text:
                    'Passengers find you by the photo, the colour and the '
                    'number plate.',
              ),
              const SizedBox(height: 20),
              if (_old?.isVerified ?? false) ...[
                const Text(
                  'If you change the type, company, model, number plate or '
                  'photos, our team checks the vehicle again before your next '
                  'new ride.',
                  style: AppText.bodySm,
                ),
                const SizedBox(height: 16),
              ],
              const Text('Vehicle type', style: AppText.labelLg),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final (type, icon) in const [
                    (VehicleType.bike, Icons.two_wheeler),
                    (VehicleType.car, Icons.directions_car_outlined),
                    (VehicleType.van, Icons.airport_shuttle_outlined),
                    (VehicleType.bus, Icons.directions_bus_outlined),
                  ]) ...[
                    Expanded(
                      child: _TypeCard(
                        icon: icon,
                        label: type == VehicleType.bus ? 'Bus' : type.label,
                        selected: _type == type,
                        onTap: _saving ? null : () => _setType(type),
                      ),
                    ),
                    if (type != VehicleType.bus) const SizedBox(width: 8),
                  ],
                ],
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _company,
                      enabled: !_saving,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: 'Company',
                        hintText: 'Toyota',
                        errorText: _fieldErrors['company'],
                      ),
                      validator: (v) => _required(v, 'company'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _model,
                      enabled: !_saving,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: 'Model',
                        hintText: 'Corolla',
                        errorText: _fieldErrors['model_name'],
                      ),
                      validator: (v) => _required(v, 'model'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _year,
                      enabled: !_saving,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(4),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Year (optional)',
                        hintText: '2021',
                      ),
                      validator: (v) {
                        if ((v ?? '').isEmpty) return null;
                        final year = int.tryParse(v!);
                        if (year == null || year < 1970 || year > yearNow + 1) {
                          return 'Enter a valid year';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _color,
                      enabled: !_saving,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Colour',
                        hintText: 'White',
                      ),
                      validator: (v) => _required(v, 'colour'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _plate,
                enabled: !_saving,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: 'Number plate',
                  hintText: 'LEA-1234',
                  prefixIcon: const Icon(Icons.pin_outlined),
                  errorText: _fieldErrors['plate_number'],
                ),
                validator: (v) => _required(v, 'number plate'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _fuel,
                decoration: const InputDecoration(
                  labelText: 'Fuel',
                  prefixIcon: Icon(Icons.local_gas_station_outlined),
                ),
                items: [
                  for (final entry in fuelTypes.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: _saving ? null : (v) => setState(() => _fuel = v!),
              ),
              const SizedBox(height: 16),
              _SeatsTile(
                type: _type,
                seats: _seats,
                errorText: _fieldErrors['seats'],
                onChanged: _saving ? null : (v) => setState(() => _seats = v),
              ),
              if (_type != VehicleType.bike)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _ac,
                  onChanged: _saving ? null : (v) => setState(() => _ac = v),
                  title: const Text('Air conditioned', style: AppText.labelLg),
                  secondary: const Icon(
                    Icons.ac_unit,
                    color: AppColors.primaryDeep,
                  ),
                ),
              const SizedBox(height: 16),
              const Text('Photos', style: AppText.labelLg),
              const SizedBox(height: 4),
              const Text(
                'A clear photo of the vehicle with the number plate visible, and its '
                'registration papers (book or card). Our team checks them before your '
                'first ride.',
                style: AppText.bodySm,
              ),
              const SizedBox(height: 12),
              DocumentPhotoCard(
                label: 'vehicle photo',
                icon: Icons.directions_car_outlined,
                aspectRatio: 4 / 3,
                enabled: !_saving,
                localPhoto: _front,
                remoteUrl: _old?.frontImage,
                onPick: (s) => _pick((p) => _front = p, s),
              ),
              const SizedBox(height: 12),
              DocumentPhotoCard(
                label: 'registration papers',
                icon: Icons.description_outlined,
                enabled: !_saving,
                localPhoto: _papers,
                remoteUrl: _old?.papersImage,
                onPick: (s) => _pick((p) => _papers = p, s),
              ),
              const SizedBox(height: 12),
              DocumentPhotoCard(
                label: 'back photo (optional)',
                icon: Icons.photo_camera_back_outlined,
                aspectRatio: 4 / 3,
                enabled: !_saving,
                localPhoto: _back,
                remoteUrl: _old?.backImage,
                onPick: (s) => _pick((p) => _back = p, s),
              ),
              const SizedBox(height: 20),
              if (_error != null) ...[
                ErrorBanner(_error!),
                const SizedBox(height: 12),
              ],
              FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Save vehicle'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TypeCard extends StatelessWidget {
  const _TypeCard({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? AppColors.secondaryContainer.withValues(alpha: 0.5)
            : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? AppColors.primaryDeep : AppColors.outlineVariant,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(
              children: [
                Icon(icon, color: AppColors.primaryDeep, size: 28),
                const SizedBox(height: 4),
                Text(label, style: AppText.labelMd),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SeatsTile extends StatelessWidget {
  const _SeatsTile({
    required this.type,
    required this.seats,
    required this.onChanged,
    this.errorText,
  });

  final VehicleType type;
  final int seats;
  final ValueChanged<int>? onChanged;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final fixed = type.minSeats == type.maxSeats;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: errorText != null ? AppColors.error : AppColors.outlineVariant,
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.event_seat_outlined, color: AppColors.primaryDeep),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Total seats (with driver)', style: AppText.labelLg),
                Text(
                  errorText ??
                      (fixed
                          ? 'A bike carries the driver + 1 passenger'
                          : '${type.label}: ${type.minSeats}–${type.maxSeats} seats'),
                  style: AppText.bodySm.copyWith(
                    color: errorText != null ? AppColors.error : null,
                  ),
                ),
              ],
            ),
          ),
          if (!fixed)
            IconButton.filledTonal(
              tooltip: tr('Fewer seats'),
              onPressed: onChanged == null || seats <= type.minSeats
                  ? null
                  : () => onChanged!(seats - 1),
              icon: const Icon(Icons.remove, size: 18),
            ),
          SizedBox(
            width: 36,
            child: Text(
              '$seats',
              textAlign: TextAlign.center,
              style: AppText.headlineSm,
            ),
          ),
          if (!fixed)
            IconButton.filled(
              tooltip: tr('More seats'),
              onPressed: onChanged == null || seats >= type.maxSeats
                  ? null
                  : () => onChanged!(seats + 1),
              icon: const Icon(Icons.add, size: 18),
            ),
        ],
      ),
    );
  }
}
