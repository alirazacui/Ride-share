import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'core/network/api_client.dart';
import 'core/storage/token_storage.dart';
import 'core/utils/photo_picker.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/data/auth_repository.dart';
import 'features/bookings/data/bookings_repository.dart';
import 'features/maps/data/geo_service.dart';
import 'features/notifications/data/notifications_repository.dart';
import 'features/notifications/notifications_controller.dart';
import 'features/profile/data/profile_repository.dart';
import 'features/rides/data/rides_repository.dart';
import 'features/vehicles/data/vehicles_repository.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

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
        ChangeNotifierProvider<NotificationsController>(
          create: (_) => NotificationsController(NotificationsRepository(api)),
        ),
        ChangeNotifierProvider<AuthController>.value(value: auth),
      ],
      child: const RideShareApp(),
    ),
  );
}
