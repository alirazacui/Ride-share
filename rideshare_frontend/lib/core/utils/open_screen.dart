import 'package:material_ui/material_ui.dart';

/// Pushes [screen] under a route [name] and returns what it pops with.
Future<T?> openScreen<T>(BuildContext context, String name, Widget screen) =>
    Navigator.of(context).push<T>(
      MaterialPageRoute<T>(
        settings: RouteSettings(name: name),
        builder: (_) => screen,
      ),
    );

void showNote(BuildContext context, String text) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
