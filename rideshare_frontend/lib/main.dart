import 'core/ui.dart';

import 'package:provider/provider.dart';

import 'app.dart';
import 'core/config/api_config.dart';
import 'core/network/api_client.dart';
import 'core/storage/token_storage.dart';
import 'core/utils/location_service.dart';
import 'core/utils/photo_picker.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/data/auth_repository.dart';
import 'features/bookings/data/bookings_repository.dart';
import 'features/maps/data/geo_service.dart';
import 'features/notifications/data/notifications_repository.dart';
import 'features/notifications/notifications_controller.dart';
import 'features/profile/data/profile_repository.dart';
import 'features/rides/data/rides_repository.dart';
import 'features/safety/data/safety_repository.dart';
import 'features/saved/data/saved_repository.dart';
import 'features/assistant/data/assistant_repository.dart';
import 'features/disputes/data/blocks_repository.dart';
import 'features/disputes/data/disputes_repository.dart';
import 'features/chat/data/chat_repository.dart';
import 'features/payments/data/payments_repository.dart';
import 'features/ratings/data/ratings_repository.dart';
import 'features/tracking/data/live_repository.dart';
import 'features/tracking/live_tracker.dart';
import 'features/vehicles/data/vehicles_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ApiConfig.load();
  await AppLanguage.load();

  final tokens = TokenStorage();
  final api = ApiClient(tokens);
  final auth = AuthController(AuthRepository(api, tokens));
  api.onSessionExpired = auth.sessionExpired;

  runApp(
    MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        Provider<ProfileRepository>.value(value: ProfileRepository(api)),
        Provider<PhotoPicker>.value(value: PhotoPicker()),
        Provider<RidesRepository>.value(value: RidesRepository(api)),
        Provider<VehiclesRepository>.value(value: VehiclesRepository(api)),
        Provider<GeoService>.value(value: GeoService()),
        Provider<BookingsRepository>.value(value: BookingsRepository(api)),
        Provider<SafetyRepository>.value(value: SafetyRepository(api)),
        Provider<AssistantRepository>.value(value: AssistantRepository(api)),
        Provider<DisputesRepository>.value(value: DisputesRepository(api)),
        Provider<BlocksRepository>.value(value: BlocksRepository(api)),
        Provider<ChatRepository>.value(value: ChatRepository(api)),
        Provider<PaymentsRepository>.value(value: PaymentsRepository(api)),
        Provider<RatingsRepository>.value(value: RatingsRepository(api)),
        Provider<SavedRepository>.value(value: SavedRepository(api)),
        Provider<LocationService>.value(value: LocationService()),
        ChangeNotifierProvider<LiveTracker>(
          create: (context) =>
              LiveTracker(LiveRepository(api), context.read<LocationService>()),
        ),
        ChangeNotifierProvider<NotificationsController>(
          create: (_) => NotificationsController(NotificationsRepository(api)),
        ),
        ChangeNotifierProvider<AuthController>.value(value: auth),
      ],
      child: const RideShareApp(),
    ),
  );
}
