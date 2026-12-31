import '../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../core/widgets/brand_bar.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/phone_input_formatter.dart';
import '../../../core/utils/photo_picker.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/error_banner.dart';
import '../../auth/auth_controller.dart';
import '../../auth/data/app_user.dart';
import '../data/profile_repository.dart';
import '../../payments/presentation/payment_details_screen.dart';
import 'document_photo_card.dart';

enum _Step { basic, cnicFront, cnicBack, licenseFront, licenseBack, review }

/// One wizard for everyone (every passenger can also be a driver):
///   gender + phone → CNIC front → CNIC back → license front → license back → review.
///
/// Only the steps that still need doing are shown — e.g. someone whose CNIC is
/// already under review only sees the license steps. Skipping the license
/// keeps the user a passenger; they can add it later from "Create ride".
class ProfileWizardScreen extends StatefulWidget {
  const ProfileWizardScreen({super.key});

  static const routeName = '/complete-profile';

  @override
  State<ProfileWizardScreen> createState() => _ProfileWizardScreenState();
}

class _ProfileWizardScreenState extends State<ProfileWizardScreen> {
  late final List<_Step> _steps;
  int _index = 0;
  bool _forward = true;

  final _basicForm = GlobalKey<FormState>();
  final _phone = TextEditingController();
  String? _gender;

  final Map<ProfileDocument, PickedPhoto> _picked = {}; // not uploaded yet
  bool _skippedLicense = false;
  bool _busy = false;
  bool _submitted = false;
  String? _error;

  AppUser get _user => context.read<AuthController>().user!;
  ProfileRepository get _repo => context.read<ProfileRepository>();

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthController>().user!;
    _phone.text = user.phone ?? '';
    _gender = user.gender;
    _steps = [
      if (user.canEditProfile) ...[
        _Step.basic,
        _Step.cnicFront,
        _Step.cnicBack,
      ],
      if (user.canEditDriver) ...[_Step.licenseFront, _Step.licenseBack],
      _Step.review,
    ];
  }

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  _Step get _step => _steps[_index];

  // ---------------------------------------------------------------------
  // Navigation
  // ---------------------------------------------------------------------
  void _goTo(int index) {
    setState(() {
      _forward = index > _index;
      _index = index;
      _error = null;
    });
  }

  void _back() {
    if (_busy) return;
    if (_index == 0 || _submitted) {
      Navigator.of(context).pop();
      return;
    }
    // Back from review after skipping the license -> the license question again.
    if (_step == _Step.review && _skippedLicense) {
      _goTo(_steps.indexOf(_Step.licenseFront));
    } else {
      _goTo(_index - 1);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiException catch (e) {
      setState(() => _error = e.fieldErrors.values.firstOrNull ?? e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _saveUser(AppUser user) =>
      context.read<AuthController>().updateUser(user);

  // ---------------------------------------------------------------------
  // Step actions
  // ---------------------------------------------------------------------
  Future<void> _continue() async {
    switch (_step) {
      case _Step.basic:
        if (_gender == null) {
          setState(() => _error = 'Please select your gender.');
          return;
        }
        if (!_basicForm.currentState!.validate()) return;
        await _run(() async {
          if (_gender != _user.gender || _phone.text != _user.phone) {
            _saveUser(
              await _repo.updateBasicInfo(gender: _gender!, phone: _phone.text),
            );
          }
          _goTo(_index + 1);
        });
      case _Step.cnicFront:
      case _Step.cnicBack:
      case _Step.licenseFront:
      case _Step.licenseBack:
        final document = _documentFor(_step)!;
        final local = _picked[document];
        if (local == null && _remoteUrl(document) == null) {
          setState(() => _error = 'Please add a photo to continue.');
          return;
        }
        await _run(() async {
          if (local != null) {
            _saveUser(await _repo.uploadDocument(document, local));
            _picked.remove(document);
          }
          if (_step == _Step.licenseFront) _skippedLicense = false;
          _goTo(_index + 1);
        });
      case _Step.review:
        await _run(_submit);
    }
  }

  void _skipLicense() {
    setState(() => _skippedLicense = true);
    _goTo(_steps.indexOf(_Step.review));
  }

  Future<void> _submit() async {
    var user = _user;
    if (user.canEditProfile) {
      user = await _repo.submitProfile();
      _saveUser(user);
    }
    if (!_skippedLicense && user.canEditDriver && user.hasLicensePictures) {
      user = await _repo.submitDriver();
      _saveUser(user);
    }
    setState(() => _submitted = true);
  }

  Future<void> _pick(ProfileDocument document, PhotoSource source) async {
    try {
      final photo = await context.read<PhotoPicker>().pick(source);
      if (photo != null) {
        setState(() {
          _picked[document] = photo;
          _error = null;
        });
      }
    } on PhotoTooLargeException {
      setState(
        () => _error = 'That photo is too large. Please try another one.',
      );
    } catch (_) {
      setState(
        () => _error =
            'Could not open the ${source == PhotoSource.camera ? 'camera' : 'gallery'}.',
      );
    }
  }

  ProfileDocument? _documentFor(_Step step) => switch (step) {
    _Step.cnicFront => ProfileDocument.cnicFront,
    _Step.cnicBack => ProfileDocument.cnicBack,
    _Step.licenseFront => ProfileDocument.licenseFront,
    _Step.licenseBack => ProfileDocument.licenseBack,
    _ => null,
  };

  String? _remoteUrl(ProfileDocument document) => switch (document) {
    ProfileDocument.cnicFront => _user.cnicFront,
    ProfileDocument.cnicBack => _user.cnicBack,
    ProfileDocument.licenseFront => _user.licenseFront,
    ProfileDocument.licenseBack => _user.licenseBack,
  };

  // ---------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    context.watch<AuthController>(); // rebuild when uploads update the user
    return PopScope(
      canPop: _index == 0 || _submitted,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: BrandBar(
          title: _submitted ? 'All done' : 'Complete your profile',
          leading: _submitted
              ? null
              : IconButton(
                  tooltip: tr('Back'),
                  icon: const Icon(Icons.arrow_back),
                  onPressed: _back,
                ),
          bottom: _submitted ? null : _progressBar(),
        ),
        body: SafeArea(
          child: _submitted
              ? const _SubmittedView()
              : Column(
                  children: [
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 320),
                        // Keep each step pinned to the top (default centres it).
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.topCenter,
                          children: [...previous, ?current],
                        ),
                        transitionBuilder: (child, animation) {
                          final incoming = child.key == ValueKey(_step)
                              ? 1.0
                              : -1.0;
                          final dx = (_forward ? 0.25 : -0.25) * incoming;
                          return FadeTransition(
                            opacity: animation,
                            child: SlideTransition(
                              position: Tween(
                                begin: Offset(dx, 0),
                                end: Offset.zero,
                              ).animate(animation),
                              child: child,
                            ),
                          );
                        },
                        child: SingleChildScrollView(
                          key: ValueKey(_step),
                          padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                          child: _stepBody(),
                        ),
                      ),
                    ),
                    _bottomBar(),
                  ],
                ),
        ),
      ),
    );
  }

  PreferredSizeWidget _progressBar() {
    final progress = (_index + 1) / _steps.length;
    return PreferredSize(
      preferredSize: const Size.fromHeight(28),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
        child: Row(
          children: [
            Expanded(
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: progress),
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOut,
                builder: (_, value, _) => ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: value,
                    minHeight: 6,
                    backgroundColor: AppColors.accent.withValues(alpha: 0.25),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'Step ${_index + 1} of ${_steps.length}',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bottomBar() {
    final isReview = _step == _Step.review;
    final label = isReview ? 'Submit for verification' : 'Continue';
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_error != null) ...[
            ErrorBanner(_error!),
            const SizedBox(height: 12),
          ],
          FilledButton(
            onPressed: _busy ? null : _continue,
            child: _busy
                ? const SizedBox.square(
                    dimension: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Colors.white,
                    ),
                  )
                : Text(label),
          ),
          if (_step == _Step.licenseFront)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextButton(
                onPressed: _busy ? null : _skipLicense,
                child: const Text("Skip — I'll only ride as a passenger"),
              ),
            ),
        ],
      ),
    );
  }

  Widget _stepBody() {
    return switch (_step) {
      _Step.basic => _basicStep(),
      _Step.cnicFront => _documentStep(
        ProfileDocument.cnicFront,
        title: 'CNIC — front side',
        subtitle:
            'Take a clear photo of the front of your CNIC. All four corners '
            'should be visible and the text easy to read.',
        label: 'CNIC front',
      ),
      _Step.cnicBack => _documentStep(
        ProfileDocument.cnicBack,
        title: 'CNIC — back side',
        subtitle: 'Now turn your CNIC over and take a photo of the back.',
        label: 'CNIC back',
      ),
      _Step.licenseFront => _documentStep(
        ProfileDocument.licenseFront,
        title: 'Want to offer rides too?',
        subtitle:
            'Add your driving license to become a driver. You can skip this and '
            'add it any time from "Create ride".',
        label: 'license front',
        icon: Icons.directions_car_outlined,
        tag: 'Optional · for drivers',
      ),
      _Step.licenseBack => _documentStep(
        ProfileDocument.licenseBack,
        title: 'Driving license — back side',
        subtitle: 'Turn your license over and take a photo of the back.',
        label: 'license back',
        icon: Icons.directions_car_outlined,
      ),
      _Step.review => _reviewStep(),
    };
  }

  Widget _header(String title, String subtitle, {String? tag}) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (tag != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              tag,
              style: const TextStyle(
                color: AppColors.primary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        Text(
          title,
          style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          style: textTheme.bodyMedium?.copyWith(
            color: AppColors.textSecondary,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _basicStep() {
    return Form(
      key: _basicForm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(
            'A little about you',
            'Your gender is used for female-only and male-only rides. Your number '
                'is shared with the driver only after a booking is accepted.',
          ),
          const Text('Gender', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final (value, label, icon) in const [
                ('MALE', 'Male', Icons.man_outlined),
                ('FEMALE', 'Female', Icons.woman_outlined),
              ]) ...[
                Expanded(
                  child: _GenderOption(
                    label: label,
                    icon: icon,
                    selected: _gender == value,
                    onTap: _busy
                        ? null
                        : () => setState(() {
                            _gender = value;
                            _error = null;
                          }),
                  ),
                ),
                if (value == 'MALE') const SizedBox(width: 12),
              ],
            ],
          ),
          const SizedBox(height: 24),
          TextFormField(
            controller: _phone,
            enabled: !_busy,
            keyboardType: TextInputType.phone,
            autofillHints: const [AutofillHints.telephoneNumber],
            inputFormatters: [PhoneInputFormatter()],
            decoration: const InputDecoration(
              labelText: 'Mobile number',
              hintText: '03001234567',
              prefixIcon: Icon(Icons.phone_outlined),
            ),
            validator: Validators.phone,
            onFieldSubmitted: (_) => _continue(),
          ),
        ],
      ),
    );
  }

  Widget _documentStep(
    ProfileDocument document, {
    required String title,
    required String subtitle,
    required String label,
    IconData icon = Icons.badge_outlined,
    String? tag,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(title, subtitle, tag: tag),
        DocumentPhotoCard(
          label: label,
          icon: icon,
          enabled: !_busy,
          localPhoto: _picked[document],
          remoteUrl: _remoteUrl(document),
          onPick: (source) => _pick(document, source),
        ),
        const SizedBox(height: 20),
        const _Tips(),
      ],
    );
  }

  Widget _reviewStep() {
    final user = _user;
    final addsLicense =
        !_skippedLicense && user.canEditDriver && user.hasLicensePictures;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(
          'Ready to submit',
          'An admin will check your documents, usually within 24 hours. You can '
              'browse rides while you wait.',
        ),
        if (user.canEditProfile) ...[
          _ReviewRow(
            icon: Icons.person_outline,
            title: 'Gender & mobile number',
            detail:
                '${user.gender == 'FEMALE' ? 'Female' : 'Male'} · ${user.phone ?? ''}',
            onEdit: () => _goTo(_steps.indexOf(_Step.basic)),
          ),
          _ReviewRow(
            icon: Icons.badge_outlined,
            title: 'CNIC pictures',
            detail: 'Front and back added',
            onEdit: () => _goTo(_steps.indexOf(_Step.cnicFront)),
          ),
        ],
        if (user.canEditDriver)
          _ReviewRow(
            icon: Icons.directions_car_outlined,
            title: 'Driving license',
            detail: addsLicense
                ? 'Front and back added — you can offer rides once verified'
                : 'Skipped — you will ride as a passenger',
            done: addsLicense,
            onEdit: () {
              setState(() => _skippedLicense = false);
              _goTo(_steps.indexOf(_Step.licenseFront));
            },
          ),
        if (addsLicense)
          _ReviewRow(
            icon: Icons.qr_code_2,
            title: 'Bank or wallet',
            detail: user.payTo == null
                ? 'Optional. Passengers can pay you without cash'
                : 'Added',
            done: user.payTo != null,
            onEdit: () => const PaymentDetailsScreen().open(context),
          ),
        const SizedBox(height: 12),
        if (addsLicense)
          const _InfoNote(
            'To offer rides you will also add your vehicle (photos and '
            'registration papers) when you tap "Create ride".',
          ),
      ],
    );
  }
}

class _GenderOption extends StatelessWidget {
  const _GenderOption({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? AppColors.accent.withValues(alpha: 0.25)
            : AppColors.inputFill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? AppColors.primary : AppColors.border,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Column(
              children: [
                Icon(icon, size: 34, color: AppColors.primary),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tips extends StatelessWidget {
  const _Tips();

  @override
  Widget build(BuildContext context) {
    const tips = [
      (Icons.wb_sunny_outlined, 'Good light, no glare or shadows'),
      (Icons.crop_free, 'All four corners inside the frame'),
      (Icons.text_fields, 'Text sharp and readable'),
    ];
    return Column(
      children: [
        for (final (icon, text) in tips)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Icon(icon, size: 18, color: AppColors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    text,
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ReviewRow extends StatelessWidget {
  const _ReviewRow({
    required this.icon,
    required this.title,
    required this.detail,
    required this.onEdit,
    this.done = true,
  });

  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onEdit;
  final bool done;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      decoration: BoxDecoration(
        color: AppColors.inputFill,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Icon(
            done ? Icons.check_circle : Icons.remove_circle_outline,
            color: done ? AppColors.primary : AppColors.textSecondary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          TextButton(onPressed: onEdit, child: const Text('Edit')),
        ],
      ),
    );
  }
}

class _InfoNote extends StatelessWidget {
  const _InfoNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.accent.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, color: AppColors.primary, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(height: 1.4))),
        ],
      ),
    );
  }
}

class _SubmittedView extends StatelessWidget {
  const _SubmittedView();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 600),
              curve: Curves.elasticOut,
              builder: (_, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.accent.withValues(alpha: 0.35),
                ),
                child: const Icon(
                  Icons.hourglass_top_rounded,
                  size: 46,
                  color: AppColors.primary,
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Documents submitted',
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Thanks! An admin will review your documents, usually within 24 hours. '
              "We'll notify you as soon as you can book rides.",
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 32),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Back to rides'),
            ),
          ],
        ),
      ),
    );
  }
}
