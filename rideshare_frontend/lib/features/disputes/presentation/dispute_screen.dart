import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/appear_in.dart';
import '../../../core/widgets/error_banner.dart';
import '../data/disputes_repository.dart';
import 'write_panel.dart';

/// Icon, colour, tint, title and explanation of where a report stands.
(IconData, Color, Color, String, String) disputeState(Dispute d) {
  if (d.mustAnswer) {
    return (
      Icons.help_outline,
      AppColors.tertiary,
      AppColors.amberTint,
      'We need your answer',
      'Please answer the question below.',
    );
  }
  if (d.status != 'RESOLVED') {
    return (
      Icons.manage_search,
      AppColors.secondary,
      AppColors.greenTint,
      'Our team is checking',
      'We look at the chat, the payment and the ride, and tell you here.',
    );
  }
  final won = (d.decision == 'UPHELD') == d.isReporter;
  return (
    won ? Icons.verified_outlined : Icons.gavel,
    won ? AppColors.secondary : AppColors.error,
    won ? AppColors.greenTint : AppColors.errorSurface,
    d.decision == 'UPHELD' ? 'Report accepted' : 'Report not accepted',
    'Read the reason below.',
  );
}

class DisputeScreen extends StatefulWidget {
  const DisputeScreen({super.key, required this.disputeId});

  static const routeName = '/dispute';
  final int disputeId;

  @override
  State<DisputeScreen> createState() => _DisputeScreenState();
}

class _DisputeScreenState extends State<DisputeScreen> {
  Dispute? _dispute;
  String? _error;
  bool _appealing = false;

  DisputesRepository get _repo => context.read<DisputesRepository>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final dispute = await _repo.load(widget.disputeId);
      if (mounted) {
        setState(() {
          _dispute = dispute;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _show(Dispute dispute) {
    if (!mounted) return;
    setState(() {
      _dispute = dispute;
      _appealing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = _dispute;
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        title: Text('Report #${widget.disputeId}', style: AppText.headlineSm),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_error != null)
              ErrorBanner(_error!, actionLabel: 'Retry', onAction: _load)
            else if (d == null)
              const Padding(
                padding: EdgeInsets.only(top: 120),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              ..._body(d),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(Dispute d) {
    final (icon, color, tint, title, text) = disputeState(d);
    return [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: tint,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 30),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppText.headlineSm.copyWith(color: color)),
                  const SizedBox(height: 4),
                  Text(text, style: AppText.bodyMd),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      Text(d.categoryLabel, style: AppText.headlineSm),
      Text(
        '${d.isReporter ? 'About' : 'By'} ${d.other}\n${d.route}',
        style: AppText.bodyMd,
      ),
      const SizedBox(height: 20),
      for (final (i, e) in d.events.indexed)
        AppearIn(
          index: i,
          child: _Event(event: e, last: i == d.events.length - 1),
        ),
      const SizedBox(height: 8),
      if (d.mustAnswer)
        WritePanel(
          key: const ValueKey('answer'),
          label: 'Your answer',
          button: 'Send answer',
          onSend: (text, photo) async =>
              _show(await _repo.answer(d.id, text, photo: photo)),
        )
      else if (d.canAppeal && !_appealing)
        OutlinedButton(
          onPressed: () => setState(() => _appealing = true),
          child: const Text('Ask for a second look'),
        )
      else if (d.canAppeal)
        WritePanel(
          key: const ValueKey('appeal'),
          label: 'Why should we look again?',
          button: 'Ask for a second look',
          onSend: (text, photo) async =>
              _show(await _repo.appeal(d.id, text, photo: photo)),
        ),
    ];
  }
}

class _Event extends StatelessWidget {
  const _Event({required this.event, required this.last});

  final DisputeEvent event;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final e = event;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              Container(
                width: 14,
                height: 14,
                margin: const EdgeInsets.only(top: 3),
                decoration: BoxDecoration(
                  color: e.isMine ? AppColors.accent : AppColors.primary,
                  shape: BoxShape.circle,
                ),
              ),
              if (!last)
                Expanded(
                  child: Container(width: 2, color: AppColors.surfaceHigh),
                ),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.isMine ? 'You' : e.label, style: AppText.labelLg),
                  Text(Formatters.dayTime(e.at), style: AppText.bodySm),
                  if (e.text.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(e.text, style: AppText.bodyMd),
                  ],
                  if (e.imageUrl != null) ...[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.network(
                        e.imageUrl!,
                        height: 170,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const Text(
                          'The picture could not be loaded.',
                          style: AppText.bodySm,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
