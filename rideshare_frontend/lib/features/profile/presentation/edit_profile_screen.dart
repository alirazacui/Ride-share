import '../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../core/widgets/brand_bar.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/open_screen.dart';
import '../../../core/utils/phone_input_formatter.dart';
import '../../../core/utils/photo_picker.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/busy_button.dart';
import '../../../core/widgets/error_banner.dart';
import '../../auth/auth_controller.dart';
import '../data/profile_repository.dart';
import 'document_photo_card.dart';

/// Phone, address and photo. Name and CNIC were checked by our team, so they
/// are shown but cannot be changed here.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  static const routeName = '/edit-profile';

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _form = GlobalKey<FormState>();
  late final _user = context.read<AuthController>().user!;
  late final _phone = TextEditingController(text: _user.phone);
  late final _address = TextEditingController(text: _user.address);
  PickedPhoto? _photo;
  bool _busy = false;
  String? _error;
  Map<String, String> _fieldErrors = const {};

  @override
  void dispose() {
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _pick(PhotoSource source) async {
    try {
      final photo = await context.read<PhotoPicker>().pick(source);
      if (photo != null && mounted) setState(() => _photo = photo);
    } on PhotoTooLargeException {
      setState(() => _error = 'That photo is too large. Please try another.');
    } catch (_) {
      setState(() => _error = 'Could not open the camera or gallery.');
    }
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
      _fieldErrors = const {};
    });
    final auth = context.read<AuthController>();
    try {
      final user = await context.read<ProfileRepository>().updateContact(
        phone: _phone.text.trim(),
        address: _address.text.trim(),
        photo: _photo,
      );
      auth.updateUser(user);
      if (!mounted) return;
      showNote(context, 'Profile saved.');
      Navigator.pop(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _fieldErrors = e.fieldErrors;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: BrandBar(title: 'Edit profile', subtitle: 'How others see you'),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: SizedBox(
              width: 170,
              child: DocumentPhotoCard(
                label: 'your photo',
                icon: Icons.person_outline,
                aspectRatio: 1,
                enabled: !_busy,
                localPhoto: _photo,
                remoteUrl: _user.profilePhoto,
                onPick: _pick,
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Drivers and passengers recognise you by this photo. Our team '
            'compares it with your CNIC.',
            textAlign: TextAlign.center,
            style: AppText.bodySm,
          ),
          const SizedBox(height: 20),
          if (_error != null) ...[
            ErrorBanner(_error!),
            const SizedBox(height: 16),
          ],
          TextFormField(
            controller: _phone,
            enabled: !_busy,
            keyboardType: TextInputType.phone,
            inputFormatters: [PhoneInputFormatter()],
            decoration: InputDecoration(
              labelText: 'Mobile number',
              prefixIcon: const Icon(Icons.phone_outlined),
              errorText: _fieldErrors['phone'],
            ),
            validator: Validators.phone,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _address,
            enabled: !_busy,
            minLines: 2,
            maxLines: 3,
            maxLength: 200,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Address (optional)',
              prefixIcon: const Icon(Icons.home_outlined),
              errorText: _fieldErrors['address'],
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.greenTint,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const Icon(Icons.lock_outline, color: AppColors.primaryDeep),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_user.fullName, style: AppText.labelLg),
                      Text(
                        [_user.email, ?_user.cnic].join('\n'),
                        style: AppText.bodySm,
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'These cannot be changed here, because our team checks '
                        'them.',
                        style: AppText.bodySm,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          BusyButton(label: 'Save', busy: _busy, onPressed: _save),
        ],
      ),
    ),
  );
}
