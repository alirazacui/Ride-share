import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text.dart';

/// "Repeat this ride": the same ride, at the same time, on more days.
class RepeatField extends StatelessWidget {
  const RepeatField({
    super.key,
    required this.first,
    required this.days,
    required this.onChanged,
  });

  static const span = 14; // days after the first ride, same as the backend
  static const maxDaysAhead = 30;

  final DateTime first;

  /// The chosen other days; empty when the ride does not repeat.
  final Set<DateTime> days;
  final ValueChanged<Set<DateTime>> onChanged;

  /// The days a ride on [first] can be repeated on.
  static List<DateTime> choices(DateTime first) {
    final now = DateTime.now();
    final last = DateTime(now.year, now.month, now.day + maxDaysAhead - 1);
    return [
      for (var i = 1; i <= span; i++)
        DateTime(first.year, first.month, first.day + i),
    ].where((d) => !d.isAfter(last)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final all = choices(first);
    if (all.isEmpty) return const SizedBox.shrink();
    final workdays = all.where((d) => d.weekday <= DateTime.friday).toSet();
    Widget chip(String label, bool selected, VoidCallback onTap) => ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      labelStyle: AppText.labelMd.copyWith(
        color: selected ? Colors.white : AppColors.primaryDeep,
      ),
      selectedColor: AppColors.primaryDeep,
      backgroundColor: Colors.white,
      side: const BorderSide(color: AppColors.surfaceHigh),
      shape: const StadiumBorder(),
    );
    bool same(Set<DateTime> set) =>
        set.length == days.length && set.containsAll(days);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            value: days.isNotEmpty,
            onChanged: (on) => onChanged(on ? all.take(3).toSet() : {}),
            secondary: const Icon(
              Icons.event_repeat,
              color: AppColors.primaryDeep,
            ),
            title: const Text('Repeat this ride', style: AppText.labelLg),
            subtitle: Text(
              days.isEmpty
                  ? 'For university or office: post it once for many days'
                  : '${days.length + 1} rides, all at the same time',
              style: AppText.bodySm,
            ),
          ),
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: days.isEmpty
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        chip(
                          'Every day',
                          same(all.toSet()),
                          () => onChanged(all.toSet()),
                        ),
                        if (workdays.isNotEmpty)
                          chip(
                            'Monday to Friday',
                            same(workdays),
                            () => onChanged(workdays),
                          ),
                        for (final day in all)
                          chip(
                            DateFormat('EEE d MMM').format(day),
                            days.contains(day),
                            () => onChanged(
                              days.contains(day)
                                  ? days.difference({day})
                                  : {...days, day},
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
