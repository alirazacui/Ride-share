import '../ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_text.dart';

/// White card with a small heading above it and lines between its rows.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (title != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Semantics(
            header: true,
            child: Text(title!, style: AppText.labelLg),
          ),
        ),
      DecoratedBox(
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.all(Radius.circular(20)),
          boxShadow: AppColors.softShadow,
        ),
        child: Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, child) in children.indexed) ...[
                if (i > 0)
                  const Divider(
                    height: 1,
                    indent: 68,
                    color: AppColors.surfaceContainer,
                  ),
                child,
              ],
            ],
          ),
        ),
      ),
    ],
  );
}

/// Row that opens something. The icon sits in a tinted square and the whole
/// row gives way a little under the finger.
class LinkRow extends StatefulWidget {
  const LinkRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.color = AppColors.primaryDeep,
    this.tint = AppColors.greenTint,
  });

  final IconData icon;
  final String title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color color;
  final Color tint;

  @override
  State<LinkRow> createState() => _LinkRowState();
}

class _LinkRowState extends State<LinkRow> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: widget.onTap,
    onHighlightChanged: (down) => setState(() => _down = down),
    child: AnimatedScale(
      scale: _down ? 0.98 : 1,
      duration: const Duration(milliseconds: 120),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: widget.tint,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(widget.icon, color: widget.color, size: 21),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: AppText.labelLg.copyWith(
                      color: widget.color == AppColors.error
                          ? AppColors.error
                          : null,
                    ),
                  ),
                  if (widget.subtitle != null) ...[
                    const SizedBox(height: 2),
                    DefaultTextStyle(
                      style: AppText.bodySm,
                      child: widget.subtitle!,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            widget.trailing ??
                (widget.onTap == null
                    ? const SizedBox.shrink()
                    : AnimatedSlide(
                        offset: Offset(_down ? 0.2 : 0, 0),
                        duration: const Duration(milliseconds: 120),
                        child: const Icon(
                          Icons.chevron_right_rounded,
                          color: AppColors.outline,
                        ),
                      )),
          ],
        ),
      ),
    ),
  );
}
