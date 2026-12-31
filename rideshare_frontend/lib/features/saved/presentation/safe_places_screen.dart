import 'package:latlong2/latlong.dart';

import '../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/open_screen.dart';
import '../../../core/widgets/appear_in.dart';
import '../../../core/widgets/brand_bar.dart';
import '../../../core/widgets/intro_card.dart';
import '../../../core/widgets/load_problem.dart';
import '../../../core/widgets/route_drive.dart';
import '../../../core/widgets/section_card.dart';
import '../../../core/widgets/skeleton.dart';
import '../../../core/widgets/text_input_dialog.dart';
import '../../rides/presentation/create/route_map_screen.dart';
import '../data/saved_repository.dart';

/// Places where the emergency contact hears "arrived safely".
class SafePlacesScreen extends StatefulWidget {
  const SafePlacesScreen({super.key});

  static const routeName = '/safe-places';

  Future<void> open(BuildContext context) =>
      openScreen<void>(context, routeName, this);

  @override
  State<SafePlacesScreen> createState() => _SafePlacesScreenState();
}

class _SafePlacesScreenState extends State<SafePlacesScreen> {
  List<SafePlace>? _places;
  String? _error;

  SavedRepository get _repo => context.read<SavedRepository>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final places = await _repo.places();
      if (mounted) {
        setState(() {
          _places = places;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _do(Future<void> Function() change) async {
    try {
      await change();
    } on ApiException catch (e) {
      if (mounted) showNote(context, e.message);
    }
    _load();
  }

  Future<void> _add() async {
    final draft = await RouteMapScreen.pick(context, points: 1);
    if (draft == null || !mounted) return;
    final stop = draft.stops.single;
    final name = await showTextInputDialog(
      context,
      title: 'Name this place',
      hint: 'Home',
      confirmLabel: 'Save',
      maxLength: 60,
      allowEmpty: false,
    );
    if (name == null || name.isEmpty) return;
    await _do(
      () => _repo.addPlace(
        SafePlace(
          name: name,
          address: stop.address.isEmpty ? stop.name : stop.address,
          position: LatLng(stop.latitude, stop.longitude),
        ),
      ),
    );
  }

  static IconData _icon(String name) {
    final n = name.toLowerCase();
    if (n.contains('home') || n.contains('ghar') || n.contains('گھر')) {
      return Icons.home_rounded;
    }
    if (n.contains('uni') || n.contains('school') || n.contains('college')) {
      return Icons.school_rounded;
    }
    if (n.contains('office') || n.contains('work')) return Icons.work_rounded;
    return Icons.place_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final places = _places;
    return Scaffold(
      appBar: const BrandBar(
        title: 'Safe places',
        subtitle: 'Your family knows you arrived',
      ),
      floatingActionButton: places == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _add,
              icon: const Icon(Icons.add_location_alt_rounded),
              label: const Text('Add a place'),
            ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            const IntroCard(
              icon: Icons.family_restroom_rounded,
              around: [
                Icons.home_rounded,
                Icons.mail_rounded,
                Icons.verified_user_rounded,
              ],
              colors: IntroCard.sun,
              color: AppColors.tertiary,
              title: 'Arrived safely',
              text:
                  'When a ride brings you to one of these places, we email '
                  'your emergency contact. Share your location on the live '
                  'map for this.',
            ),
            const SizedBox(height: 16),
            if (_error != null && places == null)
              LoadProblem(_error!, onRetry: _load, cardHeight: 80)
            else if (places == null)
              const SkeletonList(cardHeight: 80, count: 3, shrinkWrap: true)
            else if (places.isEmpty)
              const EmptyState(
                title: 'No safe places yet',
                message: 'Start with your home.',
              )
            else
              for (final (i, place) in places.indexed)
                AppearIn(
                  key: ValueKey(place.id),
                  index: i,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SectionCard(
                      children: [
                        LinkRow(
                          icon: _icon(place.name),
                          title: place.name,
                          subtitle: Text(place.address),
                          trailing: IconButton(
                            tooltip: tr('Delete place'),
                            onPressed: () =>
                                _do(() => _repo.deletePlace(place.id!)),
                            icon: const Icon(
                              Icons.delete_outline,
                              color: AppColors.error,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
