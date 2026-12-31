import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';

/// The OpenStreetMap pictures under every map in the app.
class OsmTiles extends StatefulWidget {
  const OsmTiles({super.key});

  /// Tests set their own, so nothing is downloaded.
  static TileProvider Function()? testProvider;

  @override
  State<OsmTiles> createState() => _OsmTilesState();
}

class _OsmTilesState extends State<OsmTiles> {
  late final _provider = OsmTiles.testProvider?.call() ?? NetworkTileProvider();

  /// Moves can be reported late and out of order when a map is zoomed to a ride
  /// while it opens. An old one would throw away the pictures on screen, so
  /// every report loads what the map shows now.
  late final _updates = TileUpdateTransformer.fromHandlers(
    handleData: (event, sink) {
      if (event.wasTriggeredByTap() || !mounted) return;
      final now = MapController.of(context).camera;
      sink.add(
        TileUpdateEvent(
          mapEvent: event.mapEvent,
          loadCenterOverride: now.center,
          loadZoomOverride: now.zoom,
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) => TileLayer(
    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    userAgentPackageName: 'com.rideshare.rideshare_frontend',
    tileProvider: _provider, // closed by TileLayer
    tileUpdateTransformer: _updates,
  );
}
