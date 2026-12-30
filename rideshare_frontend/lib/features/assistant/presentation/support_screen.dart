import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/route_drive.dart';
import '../../notifications/notifications_controller.dart';
import '../data/assistant_repository.dart';
import 'talk_widgets.dart';

/// Messages with our team. New answers also arrive as a notification.
class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key});

  static const routeName = '/support';

  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  final _text = TextEditingController();
  List<TeamMessage>? _messages;
  String? _error;
  bool _sending = false;
  NotificationsController? _notifications;

  AssistantRepository get _repo => context.read<AssistantRepository>();

  @override
  void initState() {
    super.initState();
    _load();
    _notifications = context.read<NotificationsController?>()
      ?..addListener(_load);
  }

  @override
  void dispose() {
    _notifications?.removeListener(_load);
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    try {
      final messages = await _repo.teamMessages();
      if (mounted) {
        setState(() {
          _messages = messages;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _send(String text) async {
    if (text.trim().isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await _repo.writeToTeam(text.trim());
      _text.clear();
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = _messages;
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(title: const Text('Our team', style: AppText.headlineSm)),
      body: Column(
        children: [
          Expanded(
            child: messages == null
                ? Center(
                    child: _error == null
                        ? const CircularProgressIndicator()
                        : null,
                  )
                : messages.isEmpty
                ? const SingleChildScrollView(
                    child: EmptyState(
                      title: 'Write to our team',
                      message:
                          'Tell us what you need. We answer here, and you get '
                          'a notification.',
                    ),
                  )
                : ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(16),
                    itemCount: messages.length,
                    itemBuilder: (_, i) {
                      final m = messages[messages.length - 1 - i];
                      return TalkBubble(
                        key: ValueKey(m.id),
                        mine: !m.fromTeam,
                        child: Text('${m.text}\n${Formatters.dayTime(m.at)}'),
                      );
                    },
                  ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: ErrorBanner(
                _error!,
                actionLabel: messages == null ? 'Retry' : null,
                onAction: messages == null ? _load : null,
              ),
            ),
          TalkComposer(
            controller: _text,
            hint: 'Write to our team',
            maxLength: 2000,
            onSend: _sending ? null : _send,
          ),
        ],
      ),
    );
  }
}
