import '../../../core/ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/photo_picker.dart';

/// Asks: camera or gallery?
Future<PhotoSource?> choosePhotoSource(BuildContext context) =>
    showModalBottomSheet<PhotoSource>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(context, PhotoSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(context, PhotoSource.gallery),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

/// A card-shaped frame for a document picture. Shows a dashed placeholder
/// until a photo is chosen, then a preview. Tapping asks camera or gallery.
class DocumentPhotoCard extends StatelessWidget {
  const DocumentPhotoCard({
    super.key,
    required this.label,
    required this.onPick,
    this.localPhoto,
    this.remoteUrl,
    this.icon = Icons.badge_outlined,
    this.aspectRatio = 1.586, // ID-card shape (85.6 × 54 mm)
    this.enabled = true,
    this.fit = BoxFit.cover,
  });

  final String label;
  final PickedPhoto? localPhoto;
  final String? remoteUrl;
  final IconData icon;
  final double aspectRatio;
  final bool enabled;
  final BoxFit fit;
  final ValueChanged<PhotoSource> onPick;

  bool get hasPhoto => localPhoto != null || remoteUrl != null;

  Future<void> _chooseSource(BuildContext context) async {
    final source = await choosePhotoSource(context);
    if (source != null) onPick(source);
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(16);
    return Semantics(
      button: true,
      label: hasPhoto ? '$label, photo added. Tap to change' : 'Add $label',
      child: AspectRatio(
        aspectRatio: aspectRatio,
        child: Material(
          color: hasPhoto
              ? Colors.black
              : AppColors.accent.withValues(alpha: 0.12),
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? () => _chooseSource(context) : null,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: hasPhoto
                  ? _Preview(
                      key: ValueKey(localPhoto ?? remoteUrl),
                      localPhoto: localPhoto,
                      remoteUrl: remoteUrl,
                      fit: fit,
                    )
                  : CustomPaint(
                      key: const ValueKey('empty'),
                      painter: _DashedBorderPainter(radius: 16),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(icon, size: 44, color: AppColors.primary),
                            const SizedBox(height: 10),
                            Text(
                              'Tap to add $label',
                              style: const TextStyle(
                                color: AppColors.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Camera or gallery',
                              style: TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({
    super.key,
    this.localPhoto,
    this.remoteUrl,
    required this.fit,
  });

  final BoxFit fit;

  final PickedPhoto? localPhoto;
  final String? remoteUrl;

  @override
  Widget build(BuildContext context) {
    final image = localPhoto != null
        ? Image.memory(localPhoto!.bytes, fit: fit)
        : Image.network(
            remoteUrl!,
            fit: fit,
            loadingBuilder: (context, child, progress) => progress == null
                ? child
                : const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  ),
            errorBuilder: (_, _, _) => const Center(
              child: Icon(Icons.broken_image_outlined, color: Colors.white70),
            ),
          );
    return Stack(
      fit: StackFit.expand,
      children: [
        image,
        Positioned(
          right: 10,
          bottom: 10,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.refresh, size: 16, color: Colors.white),
                  SizedBox(width: 6),
                  Text('Change', style: TextStyle(color: Colors.white)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  _DashedBorderPainter({required this.radius});

  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.primary.withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(1),
          Radius.circular(radius),
        ),
      );
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 14) {
        canvas.drawPath(metric.extractPath(d, d + 8), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) => old.radius != radius;
}
