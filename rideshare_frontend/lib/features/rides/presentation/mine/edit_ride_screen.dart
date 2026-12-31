import 'package:flutter/services.dart';

import '../../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../../core/widgets/brand_bar.dart';
import '../../../../core/widgets/intro_card.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_text.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/error_banner.dart';
import '../../data/ride.dart';
import '../../data/rides_repository.dart';

/// Change time, seats, fare or note of a ride nobody has booked yet.
/// The route stays as it is: for another route the driver posts a new ride.
class EditRideScreen extends StatefulWidget {
  const EditRideScreen({super.key, required this.ride});

  static const routeName = '/my-ride/edit';

  final Ride ride;

  @override
  State<EditRideScreen> createState() => _EditRideScreenState();
}

class _EditRideScreenState extends State<EditRideScreen> {
  late DateTime _departure = widget.ride.departureTime;
  late int _seats = widget.ride.totalSeats;
  late bool _negotiable = widget.ride.isNegotiable;
  late final _fare = TextEditingController(text: '${widget.ride.farePerSeat}');
  late final _notes = TextEditingController(text: widget.ride.notes);
  bool _saving = false;
  String? _error;

  int get _maxSeats => (widget.ride.vehicle.seats - 1).clamp(1, 59);

  @override
  void dispose() {
    _fare.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDeparture() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _departure.isBefore(now) ? now : _departure,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 30)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_departure),
    );
    if (time == null) return;
    setState(
      () => _departure = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  Future<void> _save() async {
    final fare = int.tryParse(_fare.text.trim());
    if (fare == null) {
      setState(() => _error = 'Enter the fare per seat');
      return;
    }
    final ride = widget.ride;
    // Only what changed: the backend checks the departure time again when sent.
    final changes = <String, dynamic>{
      if (_departure != ride.departureTime)
        'departure_time': _departure.toUtc().toIso8601String(),
      if (_seats != ride.totalSeats) 'total_seats': _seats,
      if (fare != ride.farePerSeat) 'fare_per_seat': fare,
      if (_negotiable != ride.isNegotiable) 'is_negotiable': _negotiable,
      if (_notes.text.trim() != ride.notes) 'notes': _notes.text.trim(),
    };
    if (changes.isEmpty) {
      Navigator.pop(context, false);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await context.read<RidesRepository>().updateRide(ride.id, changes);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.fieldErrors.values.firstOrNull ?? e.message;
        });
      }
    }
  }

  Widget _section(String label, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: AppText.labelLg),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BrandBar(title: 'Edit ride'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          IntroCard(
            icon: Icons.edit_road_rounded,
            around: const [Icons.schedule_rounded, Icons.event_seat_rounded],
            title: 'Your route',
            text:
                '${widget.ride.stops.first.name} to '
                '${widget.ride.stops.last.name}',
          ),
          const SizedBox(height: 20),
          _section(
            'Departure',
            OutlinedButton.icon(
              onPressed: _saving ? null : _pickDeparture,
              icon: const Icon(Icons.schedule),
              label: Text(Formatters.dayTime(_departure)),
            ),
          ),
          _section(
            'Seats for passengers',
            Row(
              children: [
                IconButton.filledTonal(
                  tooltip: tr('Fewer seats'),
                  onPressed: _saving || _seats <= 1
                      ? null
                      : () => setState(() => _seats--),
                  icon: const Icon(Icons.remove),
                ),
                SizedBox(
                  width: 56,
                  child: Text(
                    '$_seats',
                    textAlign: TextAlign.center,
                    style: AppText.headlineSm,
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: tr('More seats'),
                  onPressed: _saving || _seats >= _maxSeats
                      ? null
                      : () => setState(() => _seats++),
                  icon: const Icon(Icons.add),
                ),
                const SizedBox(width: 12),
                Text('of $_maxSeats', style: AppText.bodyMd),
              ],
            ),
          ),
          _section(
            'Fare per seat',
            TextField(
              controller: _fare,
              enabled: !_saving,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              decoration: InputDecoration(
                prefixText: AppLanguage.isUrdu ? 'روپے ' : 'Rs. ',
              ),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _negotiable,
            onChanged: _saving ? null : (v) => setState(() => _negotiable = v),
            title: const Text('Allow fare negotiation', style: AppText.labelLg),
          ),
          const SizedBox(height: 12),
          _section(
            'Note for passengers',
            TextField(
              controller: _notes,
              enabled: !_saving,
              maxLength: 300,
              minLines: 2,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'Optional'),
            ),
          ),
          if (_error != null) ErrorBanner(_error!),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving…' : 'Save changes'),
          ),
        ),
      ),
    );
  }
}
