import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens the phone's dialler with [number] filled in.
Future<void> callNumber(BuildContext context, String number) async {
  final messenger = ScaffoldMessenger.of(context);
  var opened = false;
  try {
    opened = await launchUrl(Uri(scheme: 'tel', path: number));
  } catch (_) {
    // No dialler (e.g. a computer).
  }
  if (!opened) {
    messenger.showSnackBar(
      SnackBar(content: Text('Please call $number from your phone.')),
    );
  }
}
