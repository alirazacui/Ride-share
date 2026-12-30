import 'package:material_ui/material_ui.dart';

import '../../../core/config/api_config.dart';
import '../../../core/utils/open_screen.dart';
import '../../../core/widgets/text_input_dialog.dart';

/// Shows and changes the server address. Only for test APKs.
class ServerButton extends StatefulWidget {
  const ServerButton({super.key});

  @override
  State<ServerButton> createState() => _ServerButtonState();
}

class _ServerButtonState extends State<ServerButton> {
  Future<void> _change() async {
    final text = await showTextInputDialog(
      context,
      title: 'Server address',
      message: 'The IP address of the computer that runs the server.',
      confirmLabel: 'Save',
      initialText: ApiConfig.serverUrl,
      label: 'Address',
      hint: '192.168.1.10',
      allowEmpty: false,
      validator: (text) => ApiConfig.parseServer(text) == null
          ? 'Write it like 192.168.1.10'
          : null,
    );
    final url = text == null ? null : ApiConfig.parseServer(text);
    if (url == null) return;
    await ApiConfig.choose(url);
    if (!mounted) return;
    setState(() {});
    showNote(context, 'The app now uses $url');
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: _change,
    icon: const Icon(Icons.dns_outlined, size: 18),
    label: Text('Server: ${ApiConfig.serverUrl}'),
  );
}
