import 'package:material_ui/material_ui.dart';

/// The Ride Share logo (transparent background). Shared via a Hero so it
/// glides from the splash screen into place on the next screen.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.width = 200});

  static const heroTag = 'app-logo';
  final double width;

  @override
  Widget build(BuildContext context) {
    return Hero(
      tag: heroTag,
      child: Image.asset(
        'assets/logo_transparent.png',
        width: width,
        filterQuality: FilterQuality.high,
        semanticLabel: 'Ride Share',
      ),
    );
  }
}
