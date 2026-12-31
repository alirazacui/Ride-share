import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rideshare_frontend/core/theme/app_theme.dart';
import 'package:rideshare_frontend/core/widgets/osm_tiles.dart';
import 'package:rideshare_frontend/features/maps/data/geo_service.dart';
import 'package:rideshare_frontend/features/tracking/live_tracker.dart';
import 'package:rideshare_frontend/features/tracking/presentation/live_ride_screen.dart';

import 'fakes.dart';

/// A map picture that needs [delay] to arrive.
class _Picture extends ImageProvider<_Picture> {
  _Picture(this.image, this.delay);
  final ui.Image image;
  final Duration delay;

  @override
  Future<_Picture> obtainKey(ImageConfiguration _) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Picture key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(
        Future.delayed(delay, () => ImageInfo(image: image.clone())),
      );
}

class _Tiles extends TileProvider {
  _Tiles(this.image, this.delay);
  final ui.Image image;
  final Duration delay;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    asked.add(coordinates.z);
    return _Picture(image, delay);
  }

  static final asked = <int>[];
}

class _NoRoad extends GeoService {
  @override
  Future<RoadRoute?> route(List<LatLng> points) async => null;
}

void main() {
  late ui.Image image;
  setUpAll(() async => image = await createTestImage(width: 4, height: 4));
  tearDown(() => OsmTiles.testProvider = null);

  int drawn(WidgetTester tester) => tester
      .widgetList<RawImage>(find.byType(RawImage))
      .where((i) => i.image != null && (i.opacity?.value ?? 1) == 1)
      .length;

  for (final ms in [0, 60, 150, 400, 900]) {
    testWidgets('live map shows its pictures when they need $ms ms', (
      tester,
    ) async {
      LiveRideScreen.showTiles = true;
      OsmTiles.testProvider = () => _Tiles(image, Duration(milliseconds: ms));
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      // 13 km of road, and the car 1 km from the next stop: a big jump in zoom.
      final repo = FakeLiveRepository();
      (repo.json['driver'] as Map)['location'] = {
        'latitude': 31.498,
        'longitude': 74.324,
        'seconds_ago': 2,
      };
      final tracker = LiveTracker(repo, NoLocation());
      addTearDown(tracker.dispose);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: tracker),
            Provider<GeoService>.value(value: _NoRoad()),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => LiveRideScreen.open(context, 3),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      for (var i = 0; i < 180; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      // The whole map must be covered: moving it a little adds nothing.
      double covered() => [
        for (final e in find.byType(RawImage).evaluate())
          if ((e.widget as RawImage).image != null &&
              ((e.widget as RawImage).opacity?.value ?? 1) == 1)
            tester
                .getRect(find.byWidget(e.widget))
                .intersect(tester.getRect(find.byType(FlutterMap))),
      ].fold(0, (sum, r) => sum + r.width * r.height);
      final size = tester.getSize(find.byType(FlutterMap));
      debugPrint(
        'ms=$ms zooms=${_Tiles.asked.toSet()} covered=${(covered() / size.width / size.height).toStringAsFixed(2)} n=${drawn(tester)}',
      );
      expect(covered() / size.width / size.height, greaterThan(.99));
    });
  }
}
