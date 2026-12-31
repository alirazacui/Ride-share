import '../../../core/ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';

/// One message. Slides in from the side of whoever wrote it.
class TalkBubble extends StatelessWidget {
  const TalkBubble({super.key, required this.mine, required this.child});

  final bool mine;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const round = Radius.circular(20), sharp = Radius.circular(5);
    final still = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: still ? Duration.zero : const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset((mine ? 24 : -24) * (1 - t), 0),
          child: child,
        ),
      ),
      child: Align(
        alignment: mine
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * .82,
          ),
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: mine ? AppColors.primary : Colors.white,
            borderRadius: BorderRadius.only(
              topLeft: round,
              topRight: round,
              bottomLeft: mine ? round : sharp,
              bottomRight: mine ? sharp : round,
            ),
          ),
          child: DefaultTextStyle(
            style: AppText.bodyMd.copyWith(
              color: mine ? Colors.white : AppColors.onSurface,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Three dots that hop while an answer is on its way.
class TypingDots extends StatefulWidget {
  const TypingDots({super.key});

  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!MediaQuery.disableAnimationsOf(context)) _controller.repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: tr('Writing an answer'),
    child: AnimatedBuilder(
      animation: _controller,
      builder: (_, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++)
            Transform.translate(
              offset: Offset(0, -6 * _hop(_controller.value - i * .15)),
              child: Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
                decoration: const BoxDecoration(
                  color: AppColors.secondary,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    ),
  );

  static double _hop(double t) {
    final x = t % 1;
    return x > .5 ? 0 : 1 - (4 * x - 1) * (4 * x - 1);
  }
}

/// Text field with a round send button.
class TalkComposer extends StatelessWidget {
  const TalkComposer({
    super.key,
    required this.controller,
    required this.hint,
    required this.onSend,
    required this.maxLength,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onSend;
  final int maxLength;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                minLines: 1,
                maxLines: 4,
                maxLength: maxLength,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.send,
                onSubmitted: onSend,
                decoration: InputDecoration(hintText: hint, counterText: ''),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: tr('Send'),
              constraints: const BoxConstraints.tightFor(width: 52, height: 52),
              onPressed: onSend == null ? null : () => onSend!(controller.text),
              icon: const Icon(Icons.arrow_upward_rounded),
            ),
          ],
        ),
      ),
    ),
  );
}
