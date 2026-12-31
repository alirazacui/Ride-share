import '../ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_text.dart';

/// Round photo of a person, or the first letter of the name without one.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({
    super.key,
    required this.name,
    this.photoUrl,
    this.radius = 20,
    this.color = AppColors.primaryContainer,
    this.textColor = Colors.white,
  });

  final String name;
  final String? photoUrl;
  final double radius;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    final photo = photoUrl;
    return CircleAvatar(
      radius: radius,
      backgroundColor: color,
      foregroundImage: photo == null ? null : NetworkImage(photo),
      // The letter stays when the photo cannot be loaded.
      onForegroundImageError: photo == null ? null : (_, _) {},
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        style: AppText.labelLg.copyWith(
          color: textColor,
          fontSize: radius * .8,
          height: 1,
        ),
      ),
    );
  }
}
