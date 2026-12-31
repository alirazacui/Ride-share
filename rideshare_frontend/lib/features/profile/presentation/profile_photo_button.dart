import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/ui.dart';
import '../../../core/utils/photo_picker.dart';
import '../../../core/widgets/person_avatar.dart';
import '../../../core/utils/open_screen.dart';
import '../../auth/auth_controller.dart';
import '../data/profile_repository.dart';
import 'document_photo_card.dart';

/// The user's own photo with a small camera on it. A tap takes or chooses a
/// new one, which is saved straight away.
class ProfilePhotoButton extends StatefulWidget {
  const ProfilePhotoButton({super.key, this.radius = 34, this.onTap});

  final double radius;

  /// Instead of changing the photo, once there is one.
  final VoidCallback? onTap;

  @override
  State<ProfilePhotoButton> createState() => _ProfilePhotoButtonState();
}

class _ProfilePhotoButtonState extends State<ProfilePhotoButton> {
  bool _busy = false;

  Future<void> _change() async {
    final picker = context.read<PhotoPicker>();
    final repo = context.read<ProfileRepository>();
    final auth = context.read<AuthController>();
    final source = await choosePhotoSource(context);
    if (source == null || !mounted) return;
    String note;
    try {
      final photo = await picker.pick(source);
      if (photo == null || !mounted) return;
      setState(() => _busy = true);
      auth.updateUser(await repo.savePhoto(photo));
      note = 'Your photo is saved.';
    } on PhotoTooLargeException {
      note = 'That photo is too large. Please try another.';
    } on ApiException catch (e) {
      note = e.message;
    } catch (_) {
      note = 'Could not open the camera or gallery.';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    showNote(context, note);
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthController>().user;
    final photo = user?.profilePhoto;
    final opens = photo != null && widget.onTap != null;
    final r = widget.radius;
    final tap = _busy
        ? null
        : opens
        ? widget.onTap
        : _change;
    return Semantics(
      button: true,
      container: true,
      excludeSemantics: true, // not also the letter of the name
      onTap: tap,
      label: opens
          ? tr('Your profile')
          : photo == null
          ? tr('Add your photo')
          : tr('Change your photo'),
      child: GestureDetector(
        onTap: tap,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            PersonAvatar(
              name: user?.firstName ?? '',
              photoUrl: photo,
              radius: r,
              color: AppColors.primaryDeep,
              textColor: AppColors.accent,
            ),
            if (_busy)
              const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 3,
                  color: Colors.white,
                ),
              ),
            if (!opens)
              PositionedDirectional(
                end: -2,
                bottom: -2,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.primary, width: 2),
                  ),
                  child: Icon(
                    photo == null
                        ? Icons.add_a_photo_rounded
                        : Icons.photo_camera_rounded,
                    size: r * .4,
                    color: AppColors.primaryDeep,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
