import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/photo_picker.dart';
import '../data/disputes_repository.dart';
import 'dispute_screen.dart';
import 'write_panel.dart';

/// Report a problem with the other person of a booking.
class ReportScreen extends StatefulWidget {
  const ReportScreen({
    super.key,
    required this.bookingId,
    required this.otherName,
  });

  static const routeName = '/report';
  final int bookingId;
  final String otherName;

  static const categories = [
    ('PAYMENT', 'Fare or payment', Icons.payments_outlined),
    ('DRIVING', 'Dangerous driving', Icons.speed),
    ('BEHAVIOUR', 'Rude or unsafe', Icons.sentiment_very_dissatisfied),
    ('NO_SHOW', 'Did not come', Icons.person_off_outlined),
    ('IDENTITY', 'Different person or car', Icons.no_accounts_outlined),
    ('LOST_ITEM', 'Something left behind', Icons.backpack_outlined),
    ('OTHER', 'Something else', Icons.more_horiz),
  ];

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  String? _category;

  Future<void> _send(String text, PickedPhoto? photo) async {
    final category = _category;
    if (category == null) {
      throw ApiException('Please choose what the problem is.');
    }
    int id;
    try {
      final dispute = await context.read<DisputesRepository>().report(
        bookingId: widget.bookingId,
        category: category,
        text: text,
        photo: photo,
      );
      id = dispute.id;
    } on ApiException catch (e) {
      final open = int.tryParse(e.fieldErrors['dispute'] ?? '');
      if (open == null) rethrow;
      id = open; // reported before: show that one
    }
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: DisputeScreen.routeName),
        builder: (_) => DisputeScreen(disputeId: id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.surface,
    appBar: AppBar(
      title: const Text('Report a problem', style: AppText.headlineSm),
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          '${widget.otherName} is not told that you reported this. If our team '
          'needs to ask them about it, they will learn it then.',
          style: AppText.bodyMd,
        ),
        const SizedBox(height: 20),
        const Text('What happened?', style: AppText.labelLg),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (code, label, icon) in ReportScreen.categories)
              ChoiceChip(
                avatar: Icon(
                  icon,
                  size: 18,
                  color: _category == code
                      ? Colors.white
                      : AppColors.primaryDeep,
                ),
                label: Text(label),
                labelStyle: AppText.labelMd.copyWith(
                  color: _category == code ? Colors.white : AppColors.onSurface,
                ),
                showCheckmark: false,
                selected: _category == code,
                selectedColor: AppColors.primary,
                backgroundColor: Colors.white,
                side: const BorderSide(color: AppColors.surfaceHigh),
                padding: const EdgeInsets.all(10),
                onSelected: (_) => setState(() => _category = code),
              ),
          ],
        ),
        const SizedBox(height: 20),
        WritePanel(
          label: 'Tell us what happened',
          button: 'Send report',
          onSend: _send,
        ),
      ],
    ),
  );
}
