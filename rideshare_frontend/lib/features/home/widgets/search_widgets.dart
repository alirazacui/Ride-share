import '../../../core/ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../profile/presentation/profile_photo_button.dart';
import '../../rides/data/ride_query.dart';

/// Gradient greeting card with a status strip at the bottom.
class GreetingCard extends StatelessWidget {
  const GreetingCard({
    super.key,
    required this.firstName,
    required this.onOpenProfile,
    this.activeRides,
  });

  final VoidCallback onOpenProfile;

  final String firstName;

  /// Number of upcoming rides (null while loading).
  final int? activeRides;

  static (String, IconData) _partOfDay(DateTime now) {
    final hour = now.hour;
    if (hour >= 5 && hour < 12) return ('Morning commute', Icons.wb_twilight);
    if (hour >= 12 && hour < 17) {
      return ('Afternoon commute', Icons.wb_sunny_outlined);
    }
    if (hour >= 17 && hour < 21) {
      return ('Evening commute', Icons.nights_stay_outlined);
    }
    return ('Late-night commute', Icons.dark_mode_outlined);
  }

  @override
  Widget build(BuildContext context) {
    final (label, icon) = _partOfDay(DateTime.now());
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.primaryDeep,
            AppColors.primaryContainer,
            AppColors.secondary,
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primaryDeep.withValues(alpha: 0.2),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -24,
            bottom: -24,
            child: Container(
              width: 128,
              height: 128,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.secondaryContainer.withValues(alpha: 0.10),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.secondaryContainer.withValues(
                                alpha: 0.2,
                              ),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  icon,
                                  size: 14,
                                  color: AppColors.secondaryFixed,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  label,
                                  style: AppText.labelSm.copyWith(
                                    color: AppColors.secondaryFixed,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'As-salamu alaykum, $firstName!',
                            style: AppText.headlineLgMobile.copyWith(
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Where are you commuting today?',
                            style: AppText.bodyMd.copyWith(
                              color: AppColors.onPrimaryContainer,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.accent,
                      ),
                      child: ProfilePhotoButton(
                        radius: 28,
                        onTap: onOpenProfile,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                color: Colors.black.withValues(alpha: 0.10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.verified_outlined,
                      size: 16,
                      color: AppColors.secondaryFixed,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'CNIC-checked drivers',
                        overflow: TextOverflow.ellipsis,
                        style: AppText.labelSm.copyWith(
                          color: AppColors.secondaryFixed,
                        ),
                      ),
                    ),
                    if (activeRides != null) ...[
                      const _PulsingDot(),
                      const SizedBox(width: 6),
                      Text(
                        '$activeRides upcoming ride${activeRides == 1 ? '' : 's'}',
                        style: AppText.labelSm.copyWith(
                          color: Colors.white.withValues(alpha: 0.9),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PulsingDot extends StatefulWidget {
  const _PulsingDot();

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
    value: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Respect the system "remove animations" setting.
    if (MediaQuery.of(context).disableAnimations) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween(begin: 0.35, end: 1.0).animate(_controller),
      child: Container(
        width: 8,
        height: 8,
        decoration: const BoxDecoration(
          color: AppColors.secondaryFixed,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// "Find a Shared Ride" card: pickup, drop-off, date, seats, search button.
class SearchCard extends StatefulWidget {
  const SearchCard({
    super.key,
    required this.query,
    required this.onSearch,
    required this.onUseMyLocation,
    this.locating = false,
  });

  final RideQuery query;
  final ValueChanged<RideQuery> onSearch;

  /// Asks for GPS; the parent sets `pickupPoint` on the query.
  final VoidCallback onUseMyLocation;
  final bool locating;

  @override
  State<SearchCard> createState() => _SearchCardState();
}

class _SearchCardState extends State<SearchCard> {
  late final _pickup = TextEditingController(text: widget.query.pickupText);
  late final _dropoff = TextEditingController(text: widget.query.dropoffText);
  late DateTime? _date = widget.query.date;
  late int _seats = widget.query.seats;

  static const maxSeats = 4;

  @override
  void didUpdateWidget(SearchCard old) {
    super.didUpdateWidget(old);
    // Only sync fields the parent actually changed (e.g. "Clear search"),
    // so rebuilds never wipe what the user is typing.
    final q = widget.query;
    if (q.pickupText != old.query.pickupText) _pickup.text = q.pickupText;
    if (q.dropoffText != old.query.dropoffText) _dropoff.text = q.dropoffText;
    if (q.date != old.query.date) _date = q.date;
    if (q.seats != old.query.seats) _seats = q.seats;
  }

  @override
  void dispose() {
    _pickup.dispose();
    _dropoff.dispose();
    super.dispose();
  }

  bool get _usingLocation => widget.query.pickupPoint != null;

  void _submit() {
    FocusScope.of(context).unfocus();
    widget.onSearch(
      widget.query.copyWith(
        pickupText: _usingLocation ? '' : _pickup.text.trim(),
        dropoffText: _dropoff.text.trim(),
        date: () => _date,
        seats: _seats,
      ),
    );
  }

  void _swap() {
    if (_usingLocation) return;
    final pickup = _pickup.text;
    setState(() {
      _pickup.text = _dropoff.text;
      _dropoff.text = pickup;
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 30)),
      helpText: tr('Departure date'),
      cancelText: 'Any day',
    );
    // Cancel = "any day".
    setState(() => _date = picked);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: AppColors.primaryContainer.withValues(alpha: 0.08),
            blurRadius: 20,
            spreadRadius: -4,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.near_me_outlined,
                size: 20,
                color: AppColors.primaryDeep,
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Text('Find a Shared Ride', style: AppText.labelLg),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainer,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: const Text('Route match', style: AppText.labelSm),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Stack(
            children: [
              PositionedDirectional(
                start: 21,
                top: 30,
                bottom: 30,
                child: Container(
                  width: 2,
                  color: AppColors.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              Column(
                children: [
                  _LocationField(
                    controller: _pickup,
                    label: 'Pickup location',
                    hint: 'Colony, road or landmark',
                    icon: Icons.trip_origin,
                    iconColor: AppColors.secondary,
                    readOnlyText: _usingLocation ? 'Current location' : null,
                    trailing: widget.locating
                        ? const Padding(
                            padding: EdgeInsets.all(6),
                            child: SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : IconButton(
                            tooltip: _usingLocation
                                ? 'Type a pickup instead'
                                : 'Use my current location',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              _usingLocation ? Icons.close : Icons.my_location,
                              size: 18,
                              color: AppColors.secondary,
                            ),
                            onPressed: _usingLocation
                                ? () => widget.onSearch(
                                    widget.query.copyWith(
                                      pickupPoint: () => null,
                                    ),
                                  )
                                : widget.onUseMyLocation,
                          ),
                    onSubmitted: (_) => _submit(),
                  ),
                  const SizedBox(height: 8),
                  _LocationField(
                    controller: _dropoff,
                    label: 'Drop-off landmark',
                    hint: 'Office, university or market',
                    icon: Icons.location_on,
                    iconColor: AppColors.onSurfaceVariant,
                    trailing: IconButton(
                      tooltip: tr('Swap pickup and drop-off'),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(
                        Icons.swap_vert,
                        size: 18,
                        color: AppColors.onSurfaceVariant,
                      ),
                      onPressed: _swap,
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _InfoTile(
                  icon: Icons.schedule,
                  label: 'Departure',
                  value: _date == null ? 'Any day' : Formatters.day(_date!),
                  onTap: _pickDate,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _InfoTile(
                  icon: Icons.airline_seat_recline_normal,
                  label: 'Seats',
                  value: '$_seats Rider${_seats == 1 ? '' : 's'}',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _StepButton(
                        icon: Icons.remove,
                        tooltip: tr('Fewer seats'),
                        onTap: _seats > 1
                            ? () => setState(() => _seats--)
                            : null,
                      ),
                      const SizedBox(width: 4),
                      _StepButton(
                        icon: Icons.add,
                        tooltip: tr('More seats'),
                        filled: true,
                        onTap: _seats < maxSeats
                            ? () => setState(() => _seats++)
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _submit,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primaryDeep,
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              textStyle: AppText.labelLg,
            ),
            icon: const Icon(Icons.search, size: 20),
            label: const Text('Explore Matching Carpools'),
          ),
        ],
      ),
    );
  }
}

class _LocationField extends StatelessWidget {
  const _LocationField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    required this.iconColor,
    required this.trailing,
    required this.onSubmitted,
    this.readOnlyText,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final Color iconColor;
  final Widget trailing;
  final ValueChanged<String> onSubmitted;

  /// Shown instead of the text field (e.g. "Current location").
  final String? readOnlyText;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceLow,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: iconColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr(label).toUpperCase(), style: AppText.fieldLabel),
                if (readOnlyText != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      readOnlyText!,
                      style: AppText.labelLg.copyWith(
                        color: AppColors.secondary,
                      ),
                    ),
                  )
                else
                  TextField(
                    controller: controller,
                    style: AppText.labelLg,
                    textInputAction: TextInputAction.search,
                    onSubmitted: onSubmitted,
                    decoration: InputDecoration(
                      isDense: true,
                      filled: false,
                      hintText: hint,
                      hintStyle: AppText.labelLg.copyWith(
                        color: AppColors.outline,
                        fontWeight: FontWeight.w400,
                      ),
                      contentPadding: const EdgeInsets.symmetric(vertical: 2),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                  ),
              ],
            ),
          ),
          trailing,
        ],
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceLow,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Icon(icon, size: 18, color: AppColors.onSurfaceVariant),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr(label).toUpperCase(), style: AppText.fieldLabel),
                    Text(
                      value,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.labelMd,
                    ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.filled = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: filled
            ? (enabled ? AppColors.primaryDeep : AppColors.outlineVariant)
            : AppColors.surfaceContainer,
        borderRadius: BorderRadius.circular(4),
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: onTap,
          child: SizedBox.square(
            dimension: 28,
            child: Icon(
              icon,
              size: 16,
              color: filled
                  ? Colors.white
                  : (enabled ? AppColors.onSurface : AppColors.outline),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Preferences" row of filter chips.
class PreferenceChips extends StatelessWidget {
  const PreferenceChips({
    super.key,
    required this.query,
    required this.userGender,
    required this.onChanged,
  });

  final RideQuery query;
  final String? userGender;
  final ValueChanged<RideQuery> onChanged;

  @override
  Widget build(BuildContext context) {
    final chips = <Widget>[
      _Chip(
        label: 'All Rides',
        icon: Icons.check,
        selected: !query.hasPreferences,
        onTap: () => onChanged(query.withoutPreferences()),
      ),
      if (userGender != 'MALE')
        _Chip(
          label: 'Women Only',
          icon: Icons.shield_outlined,
          selected: query.womenOnly,
          rose: true,
          onTap: () => onChanged(
            query.copyWith(womenOnly: !query.womenOnly, menOnly: false),
          ),
        ),
      if (userGender != 'FEMALE')
        _Chip(
          label: 'Men Only',
          icon: Icons.male,
          selected: query.menOnly,
          onTap: () => onChanged(
            query.copyWith(menOnly: !query.menOnly, womenOnly: false),
          ),
        ),
      _Chip(
        label: 'AC Vehicle',
        icon: Icons.ac_unit,
        selected: query.acOnly,
        onTap: () => onChanged(query.copyWith(acOnly: !query.acOnly)),
      ),
      _Chip(
        label: 'Negotiable Fare',
        icon: Icons.handshake_outlined,
        iconColor: AppColors.tertiary,
        selected: query.negotiableOnly,
        onTap: () =>
            onChanged(query.copyWith(negotiableOnly: !query.negotiableOnly)),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              const Expanded(
                child: Text('Preferences', style: AppText.labelLg),
              ),
              if (query.hasPreferences)
                GestureDetector(
                  onTap: () => onChanged(query.withoutPreferences()),
                  child: Text(
                    'Reset',
                    style: AppText.labelSm.copyWith(color: AppColors.secondary),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            itemCount: chips.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) => chips[i],
          ),
        ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.rose = false,
    this.iconColor,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool rose;
  final Color? iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color background;
    final Color foreground;
    if (selected) {
      background = rose ? AppColors.rose : AppColors.primaryDeep;
      foreground = Colors.white;
    } else {
      background = rose ? AppColors.roseTint : AppColors.surfaceContainer;
      foreground = rose ? AppColors.rose : AppColors.onSurface;
    }
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(99),
        elevation: selected || rose ? 1 : 0,
        shadowColor: Colors.black26,
        child: InkWell(
          borderRadius: BorderRadius.circular(99),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  selected ? Icons.check : icon,
                  size: 16,
                  color: selected ? foreground : (iconColor ?? foreground),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: AppText.labelMd.copyWith(
                    color: foreground,
                    fontWeight: rose ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
