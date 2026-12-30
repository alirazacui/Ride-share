import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Turn-by-turn directions in Google Maps (free, needs no API key).
Future<void> openDirections(BuildContext context, LatLng to) async {
  final messenger = ScaffoldMessenger.of(context);
  var opened = false;
  try {
    opened = await launchUrl(
      Uri.https('www.google.com', '/maps/dir/', {
        'api': '1',
        'destination': '${to.latitude},${to.longitude}',
        'travelmode': 'driving',
      }),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    // No browser or maps app.
  }
  if (!opened) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not open Google Maps.')),
    );
  }
}
