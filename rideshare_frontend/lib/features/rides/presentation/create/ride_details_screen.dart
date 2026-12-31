import 'package:flutter/services.dart';

import '../../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../../core/widgets/brand_bar.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/error_banner.dart';
import '../../../auth/auth_controller.dart';
import '../../../maps/data/geo_service.dart';
import '../../../vehicles/data/vehicle.dart';
import '../../../vehicles/data/vehicles_repository.dart';
import '../../../vehicles/presentation/add_vehicle_screen.dart';
import '../../data/rides_repository.dart';
import 'repeat_field.dart';
import 'route_map_screen.dart';

/// Step 2 of "Create ride": vehicle, who can join, seats, departure,
/// automatic fare (editable), negotiation, note — then Post.
class RideDetailsScreen extends StatefulWidget {
  const RideDetailsScreen({
    super.key,
    required this.draft,
    this.departure,
    this.seats,
  });

  /// Already told to the assistant.
  final DateTime? departure;
  final int? seats;

  static const routeName = '/create-ride/details';
  static const minLeadMinutes = 15; // same as the backend
  static const maxDaysAhead = 30;

  final RouteDraft draft;

  @override
  State<RideDetailsScreen> createState() => _RideDetailsScreenState();
}

class _RideDetailsScreenState extends State<RideDetailsScreen> {
  static const _addNewVehicle = -1;

  List<Vehicle>? _vehicles;
  String? _vehiclesError;
  Vehicle? _vehicle;

  String _gender = 'ANY';
  int _seats = 1;
  DateTime? _date;
  TimeOfDay? _time;
  Set<DateTime> _repeat = {};
  bool _negotiable = false;
  final _fare = TextEditingController();
  final _notes = TextEditingController();

  FareEstimate? _estimate;
  bool _estimating = false;
  String? _estimateError;
  bool _showBreakdown = false;

  bool _posting = false;
  String? _error;

  List<StopInput> get _stops => widget.draft.stops;

  /// Road polyline for the backend (thinned out to keep the request small).
  List<List<double>> get _geometry {
    final points = widget.draft.road?.points ?? const [];
    if (points.length < 2) return const [];
    final step = (points.length / 300).ceil().clamp(1, points.length);
    return [
      for (var i = 0; i < points.length; i += step)
        [points[i].latitude, points[i].longitude],
      if ((points.length - 1) % step != 0)
        [points.last.latitude, points.last.longitude],
    ];
  }

  @override
  void initState() {
    super.initState();
    _fare.addListener(() => setState(() {}));
    if (widget.departure case final at?) {
      _date = DateTime(at.year, at.month, at.day);
      _time = TimeOfDay.fromDateTime(at);
    }
    _seats = widget.seats ?? 1;
    _loadVehicles();
  }

  @override
  void dispose() {
    _fare.dispose();
    _notes.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------------
  // Vehicles
  // -------------------------------------------------------------------
  Future<void> _loadVehicles({int? select}) async {
    setState(() => _vehiclesError = null);
    try {
      final list = await context.read<VehiclesRepository>().myVehicles();
      if (!mounted) return;
      final verified = list.where((v) => v.isVerified).toList();
      setState(() => _vehicles = list);
      final pick = select != null
          ? list.where((v) => v.id == select && v.isVerified).firstOrNull
          : (verified.length == 1 ? verified.first : null);
      if (pick != null) _selectVehicle(pick);
    } on ApiException catch (e) {
      if (mounted) setState(() => _vehiclesError = e.message);
    }
  }

  Future<void> _onVehicleChosen(int? id) async {
    if (id == _addNewVehicle) {
      final created = await Navigator.of(context).push<Vehicle>(
        MaterialPageRoute(
          settings: const RouteSettings(name: AddVehicleScreen.routeName),
          builder: (_) => const AddVehicleScreen(),
        ),
      );
      if (created != null && mounted) {
        await _loadVehicles(select: created.id);
        if (!created.isVerified && mounted) {
          _toast('Vehicle saved. You can use it once our team verifies it.');
        }
      }
      return;
    }
    final vehicle = _vehicles?.firstWhere((v) => v.id == id);
    if (vehicle != null) _selectVehicle(vehicle);
  }

  void _selectVehicle(Vehicle vehicle) {
    setState(() {
      _vehicle = vehicle;
      _seats = _seats.clamp(1, vehicle.passengerSeats.clamp(1, 60));
    });
    _loadEstimate();
  }

  // -------------------------------------------------------------------
  // Fare
  // -------------------------------------------------------------------
  Future<void> _loadEstimate() async {
    final vehicle = _vehicle;
    if (vehicle == null) return;
    setState(() {
      _estimating = true;
      _estimateError = null;
    });
    try {
      final estimate = await context.read<RidesRepository>().fareEstimate(
        vehicleId: vehicle.id,
        stops: _stops,
        geometry: _geometry,
      );
      if (!mounted) return;
      setState(() {
        _estimate = estimate;
        _fare.text = '${estimate.suggestedFare}';
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _estimateError = e.message);
    } finally {
      if (mounted) setState(() => _estimating = false);
    }
  }

  int? get _fareValue => int.tryParse(_fare.text.trim());

  String? get _fareProblem {
    final estimate = _estimate;
    final fare = _fareValue;
    if (estimate == null) return null;
    if (fare == null) return 'Enter the fare per seat';
    if (fare < estimate.minFare) {
      return 'Minimum fare is ${Formatters.rupees(estimate.minFare)}';
    }
    if (fare > estimate.maxFare) {
      return 'Maximum for this route is ${Formatters.rupees(estimate.maxFare)}';
    }
    return null;
  }

  // -------------------------------------------------------------------
  // Departure
  // -------------------------------------------------------------------
  DateTime? get _departure {
    if (_date == null || _time == null) return null;
    return DateTime(
      _date!.year,
      _date!.month,
      _date!.day,
      _time!.hour,
      _time!.minute,
    );
  }

  String? get _departureProblem {
    final departure = _departure;
    if (departure == null) return null;
    if (departure.isBefore(
      DateTime.now().add(
        const Duration(minutes: RideDetailsScreen.minLeadMinutes),
      ),
    )) {
      return 'Choose a time at least ${RideDetailsScreen.minLeadMinutes} minutes from now, '
          'so passengers have time to book.';
    }
    return null;
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: RideDetailsScreen.maxDaysAhead)),
      helpText: tr('Departure date'),
    );
    if (picked == null) return;
    setState(() {
      _date = picked;
      _repeat = _repeat.intersection(RepeatField.choices(picked).toSet());
    });
  }

  Future<void> _pickTime() async {
    final soon = DateTime.now().add(const Duration(minutes: 30));
    final picked = await showTimePicker(
      context: context,
      initialTime:
          _time ?? TimeOfDay(hour: soon.hour, minute: (soon.minute ~/ 15) * 15),
      helpText: tr('Departure time'),
    );
    if (picked != null) setState(() => _time = picked);
  }

  // -------------------------------------------------------------------
  // Post
  // -------------------------------------------------------------------
  String? get _blocker {
    if (_vehicle == null) return 'Choose a vehicle';
    if (_estimate == null) return 'Calculating fare…';
    if (_departure == null) return 'Choose departure date and time';
    return _departureProblem ?? _fareProblem;
  }

  Future<void> _post() async {
    final problem = _blocker;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _posting = true;
      _error = null;
    });
    try {
      await context.read<RidesRepository>().createRide(
        NewRide(
          vehicleId: _vehicle!.id,
          stops: _stops,
          geometry: _geometry,
          durationMinutes: widget.draft.road?.durationMinutes,
          departureTime: _departure!,
          seats: _seats,
          genderPreference: _gender,
          farePerSeat: _fareValue!,
          isNegotiable: _negotiable,
          notes: _notes.text.trim(),
          repeatDates: _repeat.toList()..sort(),
        ),
      );
      if (!mounted) return;
      await _showPosted();
      if (!mounted) return;
      // Back to Home (pops both create-ride screens).
      Navigator.of(context).popUntil((route) => route.isFirst);
    } on ApiException catch (e) {
      setState(() => _error = e.fieldErrors.values.firstOrNull ?? e.message);
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  Future<void> _showPosted() {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(
          Icons.check_circle,
          color: AppColors.secondary,
          size: 48,
        ),
        title: Text(
          _repeat.isEmpty
              ? 'Your ride is live!'
              : 'Your ${_repeat.length + 1} rides are live!',
        ),
        content: Text(
          '${_stops.first.name} → ${_stops.last.name}\n'
          '${Formatters.dayTime(_departure!)} • ${Formatters.rupees(_fareValue!)} per seat\n\n'
          "Passengers can now find and book it. We'll notify you about every request.",
          textAlign: TextAlign.center,
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  // -------------------------------------------------------------------
  // UI
  // -------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final userGender = context.watch<AuthController>().user?.gender;
    return Scaffold(
      appBar: BrandBar(
        title: 'Ride details',
        subtitle: 'Time, seats and price',
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          _RouteSummary(
            stops: _stops,
            road: widget.draft.road,
            estimate: _estimate,
          ),
          _section('Vehicle', _vehicleField()),
          _section('Who can join', _genderChips(userGender)),
          _section('Seats for passengers', _seatsField()),
          _section('Departure', _departureField()),
          _section('Fare per seat', _fareSection()),
          _section('Note for passengers (optional)', _notesField()),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: const BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Color(0x14000000),
                blurRadius: 12,
                offset: Offset(0, -4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_error != null) ...[
                ErrorBanner(_error!),
                const SizedBox(height: 10),
              ],
              FilledButton.icon(
                onPressed: _posting ? null : _post,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primaryDeep,
                ),
                icon: _posting
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.send_rounded),
                label: const Text('Post ride'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(String title, Widget child) => Padding(
    padding: const EdgeInsets.only(top: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: AppText.labelLg),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );

  Widget _vehicleField() {
    final vehicles = _vehicles;
    if (_vehiclesError != null) {
      return ErrorBanner(
        _vehiclesError!,
        actionLabel: 'Retry',
        onAction: _loadVehicles,
      );
    }
    if (vehicles == null) return const LinearProgressIndicator();

    String status(Vehicle v) => switch (v.status) {
      'VERIFIED' =>
        '${v.plateNumber} • ${v.passengerSeats} passenger seat'
            '${v.passengerSeats == 1 ? '' : 's'}',
      'REJECTED' => 'Rejected by admin',
      _ => 'Awaiting admin approval',
    };

    return DropdownButtonFormField<int>(
      initialValue: _vehicle?.id,
      isExpanded: true,
      itemHeight: 64,
      decoration: const InputDecoration(
        prefixIcon: Icon(Icons.directions_car_outlined),
      ),
      hint: Text(
        vehicles.isEmpty ? 'Add your first vehicle' : 'Choose a vehicle',
      ),
      items: [
        for (final v in vehicles)
          DropdownMenuItem(
            value: v.id,
            enabled: v.isVerified,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${v.title} (${v.type.label})',
                  overflow: TextOverflow.ellipsis,
                  style: AppText.labelLg.copyWith(
                    color: v.isVerified ? null : AppColors.outline,
                  ),
                ),
                Text(
                  status(v),
                  style: AppText.bodySm.copyWith(
                    color: v.isVerified ? null : AppColors.tertiary,
                  ),
                ),
              ],
            ),
          ),
        DropdownMenuItem(
          value: _addNewVehicle,
          child: Row(
            children: [
              const Icon(Icons.add_circle_outline, color: AppColors.secondary),
              const SizedBox(width: 8),
              Text(
                'Add new vehicle',
                style: AppText.labelLg.copyWith(color: AppColors.secondary),
              ),
            ],
          ),
        ),
      ],
      selectedItemBuilder: (_) => [
        for (final v in vehicles)
          Text(v.title, overflow: TextOverflow.ellipsis),
        const Text('Add new vehicle'),
      ],
      onChanged: _posting ? null : _onVehicleChosen,
    );
  }

  Widget _genderChips(String? userGender) {
    final options = [
      ('ANY', 'Anyone', Icons.groups_outlined),
      if (userGender == 'FEMALE') ('FEMALE_ONLY', 'Women only', Icons.female),
      if (userGender == 'MALE') ('MALE_ONLY', 'Men only', Icons.male),
    ];
    return Wrap(
      spacing: 8,
      children: [
        for (final (value, label, icon) in options)
          ChoiceChip(
            selected: _gender == value,
            onSelected: (_) => setState(() => _gender = value),
            showCheckmark: false,
            avatar: Icon(icon, size: 18),
            label: Text(label),
            selectedColor: value == 'FEMALE_ONLY'
                ? AppColors.roseTint
                : AppColors.secondaryContainer.withValues(alpha: 0.6),
          ),
      ],
    );
  }

  Widget _seatsField() {
    final max = _vehicle?.passengerSeats;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: AppColors.softShadow,
      ),
      child: Row(
        children: [
          const Icon(Icons.event_seat_outlined, color: AppColors.primaryDeep),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              max == null
                  ? 'Choose a vehicle first'
                  : max == 1
                  ? '1 seat (one seat is kept for you)'
                  : 'Up to $max (one seat is kept for you)',
              style: AppText.bodySm,
            ),
          ),
          IconButton.filledTonal(
            tooltip: tr('Fewer seats'),
            onPressed: max == null || _seats <= 1
                ? null
                : () => setState(() => _seats--),
            icon: const Icon(Icons.remove, size: 18),
          ),
          SizedBox(
            width: 36,
            child: Text(
              '$_seats',
              textAlign: TextAlign.center,
              style: AppText.headlineSm,
            ),
          ),
          IconButton.filled(
            tooltip: tr('More seats'),
            onPressed: max == null || _seats >= max
                ? null
                : () => setState(() => _seats++),
            icon: const Icon(Icons.add, size: 18),
          ),
        ],
      ),
    );
  }

  Widget _departureField() {
    Widget tile(
      IconData icon,
      String label,
      String? value,
      VoidCallback onTap,
    ) => Expanded(
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: _posting ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(icon, color: AppColors.primaryDeep),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr(label).toUpperCase(), style: AppText.fieldLabel),
                      Text(
                        value ?? 'Tap to choose',
                        style: AppText.labelLg.copyWith(
                          color: value == null ? AppColors.outline : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final problem = _departureProblem;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            tile(
              Icons.calendar_today_outlined,
              'Date',
              _date == null ? null : Formatters.day(_date!),
              _pickDate,
            ),
            const SizedBox(width: 8),
            tile(
              Icons.schedule,
              'Time',
              _time == null
                  ? null
                  : Formatters.clock(_time!.hour, _time!.minute),
              _pickTime,
            ),
          ],
        ),
        if (_date != null) ...[
          const SizedBox(height: 8),
          RepeatField(
            first: _date!,
            days: _repeat,
            onChanged: _posting ? (_) {} : (d) => setState(() => _repeat = d),
          ),
        ],
        if (problem != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              problem,
              style: AppText.bodySm.copyWith(color: AppColors.error),
            ),
          ),
      ],
    );
  }

  Widget _fareSection() {
    final estimate = _estimate;
    if (_vehicle == null) {
      return const _Hint('Choose a vehicle to calculate the fare.');
    }
    if (_estimating) return const LinearProgressIndicator();
    if (_estimateError != null) {
      return ErrorBanner(
        _estimateError!,
        actionLabel: 'Retry',
        onAction: _loadEstimate,
      );
    }
    if (estimate == null) return const SizedBox.shrink();

    final b = estimate.breakdown;
    final fare = _fareValue ?? estimate.suggestedFare;
    final changed = _fareValue != null && _fareValue != estimate.suggestedFare;

    // Material (not a coloured Container) so the switch's ripple shows.
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: _fareContent(estimate, b, fare, changed),
      ),
    );
  }

  Widget _fareContent(
    FareEstimate estimate,
    Map<String, dynamic> b,
    int fare,
    bool changed,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Suggested by Ride Share', style: AppText.bodySm),
                  Text(
                    Formatters.rupees(estimate.suggestedFare),
                    style: AppText.headlineLgMobile.copyWith(
                      color: AppColors.primaryDeep,
                    ),
                  ),
                  Text(
                    'for the full route • ${Formatters.km(estimate.distanceKm)}',
                    style: AppText.bodySm,
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _showBreakdown = !_showBreakdown),
              child: Text(_showBreakdown ? 'Hide' : 'How?'),
            ),
          ],
        ),
        if (_showBreakdown) ...[const SizedBox(height: 8), _Breakdown(b: b)],
        const SizedBox(height: 14),
        TextField(
          controller: _fare,
          enabled: !_posting,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            labelText: 'Your fare per seat (you can change it)',
            prefixText: AppLanguage.isUrdu ? 'روپے ' : 'Rs. ',
            errorText: _fareProblem,
            suffixIcon: changed
                ? TextButton(
                    onPressed: () => _fare.text = '${estimate.suggestedFare}',
                    child: const Text('Use suggested'),
                  )
                : null,
          ),
        ),
        if (_stops.length > 2) ...[
          const SizedBox(height: 14),
          Text(
            'Passengers going part of the way pay their share of the distance:',
            style: AppText.bodySm,
          ),
          const SizedBox(height: 6),
          for (var i = 1; i < _stops.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  const Icon(
                    Icons.subdirectory_arrow_right,
                    size: 16,
                    color: AppColors.outline,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${_stops.first.name} → ${_stops[i].name}',
                      overflow: TextOverflow.ellipsis,
                      style: AppText.labelMd,
                    ),
                  ),
                  Text(
                    Formatters.rupees(estimate.fareTo(i, fare)),
                    style: AppText.labelMd.copyWith(
                      color: AppColors.primaryDeep,
                    ),
                  ),
                ],
              ),
            ),
        ],
        const Divider(height: 24),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _negotiable,
          onChanged: _posting ? null : (v) => setState(() => _negotiable = v),
          title: const Text('Allow fare negotiation', style: AppText.labelLg),
          subtitle: const Text(
            'Passengers can offer a different fare when they book.',
            style: AppText.bodySm,
          ),
        ),
      ],
    );
  }

  Widget _notesField() => TextField(
    controller: _notes,
    enabled: !_posting,
    maxLength: 300,
    maxLines: 3,
    minLines: 2,
    textCapitalization: TextCapitalization.sentences,
    decoration: const InputDecoration(
      hintText: 'e.g. No children please • No smoking • Small bags only',
    ),
  );
}

class _RouteSummary extends StatelessWidget {
  const _RouteSummary({required this.stops, this.road, this.estimate});

  final List<StopInput> stops;
  final RoadRoute? road;
  final FareEstimate? estimate;

  @override
  Widget build(BuildContext context) {
    final km = estimate?.distanceKm ?? road?.distanceKm;
    final minutes = road?.durationMinutes ?? estimate?.durationMinutes;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: AppColors.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.route, color: AppColors.secondary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${stops.length} stops', style: AppText.labelLg),
              ),
              if (km != null)
                Text(
                  '${Formatters.km(km)}${minutes != null ? ' • ${Formatters.duration(minutes)}' : ''}',
                  style: AppText.labelSm.copyWith(color: AppColors.secondary),
                ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < stops.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i == 0
                          ? const Color(0xFF2E7D32)
                          : i == stops.length - 1
                          ? const Color(0xFFC62828)
                          : const Color(0xFFEF6C00),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      stops[i].name,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.labelMd,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Breakdown extends StatelessWidget {
  const _Breakdown({required this.b});

  final Map<String, dynamic> b;

  @override
  Widget build(BuildContext context) {
    String n(Object? v) =>
        v is num ? (v == v.roundToDouble() ? '${v.round()}' : '$v') : '$v';
    final factor = (b['fuel_factor'] as num?) ?? 1;
    final rows = [
      ('Distance', '${n(b['distance_km'])} km'),
      ('Mileage', '${n(b['km_per_litre'])} km per litre'),
      ('Fuel price', 'Rs. ${n(b['fuel_price_per_litre'])} per litre'),
      if (factor != 1) ('Fuel type', '× ${n(factor)} of petrol cost'),
      ('Fuel for the trip', 'Rs. ${n(b['trip_fuel_cost'])}'),
      (
        '+ Wear & tear',
        '${n(b['wear_and_tear_percent'])}% → Rs. ${n(b['trip_cost'])}',
      ),
      ('Shared by', '${n(b['vehicle_seats'])} seats (incl. yours)'),
      if (b['base_fare'] != null) ...[
        ('Distance cost per seat', 'Rs. ${n(b['distance_cost_per_seat'])}'),
        ('+ Base fare', 'Rs. ${n(b['base_fare'])}'),
      ],
      ('Per seat', 'Rs. ${n(b['per_seat'])} (rounded)'),
    ];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceLow,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(child: Text(label, style: AppText.bodySm)),
                  Text(value, style: AppText.labelMd),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      boxShadow: AppColors.softShadow,
    ),
    child: Text(text, style: AppText.bodySm),
  );
}
