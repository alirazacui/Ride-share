import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/ui.dart';

/// The user looked at the warning and did not go on.
class ChangedMind implements Exception {
  const ChangedMind();
}

/// Sends "arrived" or "ride completed". When the server finds it too early (the
/// car is far away, or little time has passed) the reason is shown first and
/// [question] is asked. A yes always works, because real rides end early too.
Future<T> askIfEarly<T>(
  BuildContext context,
  Future<T> Function(bool sure) send, {
  required String question,
}) async {
  try {
    return await send(false);
  } on ApiException catch (e) {
    if (e.code != 'not_there_yet' || !context.mounted) rethrow;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(
          Icons.wrong_location_outlined,
          color: AppColors.tertiary,
          size: 44,
        ),
        title: const Text('Not there yet?'),
        content: Text('${e.message}\n$question'),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Yes, end it here'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('No, keep riding'),
          ),
        ],
      ),
    );
    if (sure != true) throw const ChangedMind();
    return send(true);
  }
}

/// Shown for some minutes after "arrived", until someone pays or rates.
class UndoDropCard extends StatelessWidget {
  const UndoDropCard({super.key, required this.asDriver, required this.onUndo});

  final bool asDriver;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    decoration: BoxDecoration(
      color: AppColors.amberTint,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          asDriver
              ? 'Tapped "Dropped off" by mistake? You can take it back for 10 '
                    'minutes.'
              : 'Still in the car? Tell us, and the ride goes on.',
          style: AppText.bodyMd,
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: onUndo,
          icon: const Icon(Icons.undo_rounded),
          label: Text(asDriver ? 'Undo drop-off' : 'I am still in the car'),
        ),
      ],
    ),
  );
}
