import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/ui.dart';

import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/brand_bar.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/location_service.dart';
import '../../../core/utils/open_screen.dart';
import '../../../core/utils/phone_call.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/section_card.dart';
import '../data/safety_repository.dart';
import 'emergency_contact_screen.dart';
import 'pulse_rings.dart';

/// Emergency help. One tap starts a short countdown (so a pocket press can be
/// stopped), then the location goes to the emergency contact and the admins.
class SosScreen extends StatefulWidget {
  const SosScreen({super.key});

  static const routeName = '/sos';
  static const countdownSeconds = 3;

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: routeName),
      builder: (_) => const SosScreen(),
    ),
  );

  @override
  State<SosScreen> createState() => _SosScreenState();
}

class _SosScreenState extends State<SosScreen> {
  SosIncident? _incident;
  EmergencyContact? _contact;
  bool _contactKnown = false;
  int? _countdown;
  bool _busy = false;
  String? _error;
  Timer? _countdownTimer;
  Timer? _refreshTimer;
  int _ticks = 0;

  SafetyRepository get _repo => context.read<SafetyRepository>();
  LocationService get _location => context.read<LocationService>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _refreshTimer?.cancel();
    super.dispose();
  }

  /// Problems here are ignored: the SOS button works without this information.
  Future<void> _load() async {
    final repo = _repo;
    try {
      final contact = await repo.contact();
      if (mounted) {
        setState(() {
          _contact = contact;
          _contactKnown = true;
        });
      }
    } on ApiException catch (_) {}
    try {
      final active = await repo.activeSos();
      if (mounted && active != null && _incident == null) _showActive(active);
    } on ApiException catch (_) {}
  }

  void _showActive(SosIncident incident) {
    setState(() => _incident = incident);
    _refreshTimer ??= Timer.periodic(
      const Duration(seconds: 10),
      (_) => _refresh(),
    );
  }

  /// Every 10 seconds: is an admin on it? Every 30 seconds: where are we now?
  Future<void> _refresh() async {
    final id = _incident?.id;
    if (id == null || _busy) return;
    final repo = _repo;
    try {
      final active = await repo.activeSos();
      if (!mounted) return;
      if (active == null) {
        _close('This emergency has been closed.');
        return;
      }
      setState(() => _incident = active);
    } on ApiException catch (_) {
      return; // offline: try again next time
    }
    if (++_ticks % 3 == 0) await _sendPosition(id);
  }

  Future<void> _sendPosition(int id) async {
    final repo = _repo;
    final position = await _location.current();
    if (position == null) return;
    try {
      final updated = await repo.updateLocation(id, position);
      if (mounted && _incident != null) setState(() => _incident = updated);
    } on ApiException catch (_) {}
  }

  void _close(String message) {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    setState(() => _incident = null);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _startCountdown() {
    HapticFeedback.heavyImpact();
    setState(() {
      _error = null;
      _countdown = SosScreen.countdownSeconds;
    });
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final left = _countdown! - 1;
      if (left > 0) {
        HapticFeedback.mediumImpact();
        setState(() => _countdown = left);
      } else {
        timer.cancel();
        setState(() => _countdown = null);
        _send();
      }
    });
  }

  void _stopCountdown() {
    _countdownTimer?.cancel();
    setState(() => _countdown = null);
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final repo = _repo;
    // The alert goes out at once with the position the phone already has;
    // the exact one follows. Never wait long for GPS in an emergency.
    final quick = await _location.lastKnown().timeout(
      const Duration(seconds: 4),
      onTimeout: () => null,
    );
    try {
      final incident = await repo.sendSos(
        quick,
        device: kIsWeb ? 'Web browser' : defaultTargetPlatform.name,
      );
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      setState(() => _busy = false);
      _showActive(incident);
      await _sendPosition(incident.id);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '${e.message} Call 15 (Police) or 1122 (Rescue) now.';
      });
    }
  }

  Future<void> _markSafe() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Are you safe?'),
        content: const Text(
          'This closes the emergency. Your contact will be told you are safe.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('No, keep it on'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Yes, I am safe'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _repo.markSafe(_incident!.id);
      if (mounted) _close('Marked safe.');
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setProblem(SosIncident i, String problem) async {
    try {
      final updated = await _repo.setProblem(i.id, problem);
      if (mounted && _incident != null) setState(() => _incident = updated);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _copyLink(SosIncident i) async {
    await Clipboard.setData(ClipboardData(text: i.shareUrl));
    if (mounted) showNote(context, 'Link copied.');
  }

  Future<void> _shareOnWhatsApp(SosIncident i) async {
    final text = 'I need help. Follow me live: ${i.shareUrl}';
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.https('wa.me', '/', {'text': text}),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      // No browser or WhatsApp: the link can still be copied.
    }
    if (!opened && mounted) await _copyLink(i);
  }

  Future<void> _editContact() async {
    final saved = await Navigator.of(context).push<EmergencyContact>(
      MaterialPageRoute(
        settings: const RouteSettings(name: EmergencyContactScreen.routeName),
        builder: (_) => const EmergencyContactScreen(),
      ),
    );
    if (saved != null && mounted) setState(() => _contact = saved);
  }

  @override
  Widget build(BuildContext context) {
    final incident = _incident;
    return Scaffold(
      appBar: BrandBar(
        title: 'Emergency help',
        subtitle: 'We are with you',
        colors: AppColors.dangerGradient,
      ),
      // Always in reach, however long the page is.
      bottomNavigationBar: incident == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: OutlinedButton(
                  onPressed: _busy ? null : _markSafe,
                  child: const Text('I am safe now'),
                ),
              ),
            ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
        children: [
          if (_error != null) ...[
            ErrorBanner(_error!),
            const SizedBox(height: 16),
          ],
          if (incident != null) ..._active(incident) else ..._idle(),
          const SizedBox(height: 24),
          SectionCard(
            title: 'Call for help',
            children: [
              _callRow(Icons.local_police_outlined, 'Police', '15'),
              _callRow(
                Icons.medical_services_outlined,
                'Rescue and ambulance',
                '1122',
              ),
              if (_contact != null)
                _callRow(Icons.person_outline, _contact!.name, _contact!.phone),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _idle() {
    final counting = _countdown != null;
    return [
      Text(
        counting
            ? 'Sending in $_countdown. Tap to stop.'
            : 'Tap the button if you are in danger. We share your location with '
                  'your emergency contact, and our team will call you.',
        textAlign: TextAlign.center,
        style: AppText.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
      ),
      const SizedBox(height: 28),
      Center(
        child: PulseRings(
          size: 200,
          color: AppColors.error,
          urgent: counting,
          child: Semantics(
            button: true,
            label: counting ? 'Stop the SOS' : 'Send SOS',
            child: Material(
              color: AppColors.error,
              shape: const CircleBorder(),
              elevation: 6,
              shadowColor: AppColors.error,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const Key('sos-button'),
                onTap: _busy
                    ? null
                    : counting
                    ? _stopCountdown
                    : _startCountdown,
                child: SizedBox.square(
                  dimension: 200,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (counting)
                        SizedBox.square(
                          dimension: 176,
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(begin: 1, end: 0),
                            duration: const Duration(
                              seconds: SosScreen.countdownSeconds,
                            ),
                            builder: (_, left, _) => CircularProgressIndicator(
                              value: left,
                              strokeWidth: 7,
                              strokeCap: StrokeCap.round,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      if (_busy)
                        const CircularProgressIndicator(color: Colors.white)
                      else
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          transitionBuilder: (child, animation) =>
                              ScaleTransition(
                                scale: animation,
                                child: FadeTransition(
                                  opacity: animation,
                                  child: child,
                                ),
                              ),
                          child: Text(
                            counting ? '$_countdown' : 'SOS',
                            key: ValueKey(_countdown),
                            style: AppText.headlineSm.copyWith(
                              fontSize: counting ? 72 : 48,
                              height: 1,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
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
      const SizedBox(height: 16),
      if (_contactKnown) _contactCard(),
    ];
  }

  Widget _contactCard() {
    final contact = _contact;
    return Material(
      color: contact == null ? AppColors.errorSurface : AppColors.inputFill,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: _editContact,
        title: Text(
          contact == null
              ? 'Add an emergency contact'
              : '${contact.name} (${contact.relation})',
          style: AppText.labelLg,
        ),
        subtitle: Text(
          contact == null
              ? 'Without one, only our team is alerted.'
              : 'Will be emailed at ${contact.email}',
          style: AppText.bodySm,
        ),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }

  List<Widget> _active(SosIncident i) => [
    Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.error,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Center(
            child: PulseRings(
              size: 64,
              color: Colors.white,
              child: CircleAvatar(
                radius: 32,
                backgroundColor: Colors.white,
                child: Icon(Icons.cell_tower, size: 34, color: AppColors.error),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            i.isBeingHandled
                ? 'An admin is handling this'
                : 'Your SOS has been sent',
            style: AppText.headlineLgMobile.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 6),
          Text(
            i.isBeingHandled
                ? 'Keep your phone near you. They will call you.'
                : 'Our team has been alerted and will call you. Sent at '
                      '${Formatters.time(i.createdAt)}.',
            style: AppText.bodyMd.copyWith(color: Colors.white),
          ),
        ],
      ),
    ),
    const SizedBox(height: 12),
    _fact(
      i.contactEmailed,
      i.contactEmailed
          ? '${i.contactName} was emailed'
          : i.contactName.isEmpty
          ? 'You have no emergency contact saved'
          : '${i.contactName} could not be emailed. Call them yourself.',
    ),
    _fact(
      i.hasLocation,
      i.hasLocation
          ? 'Your location is shared while this screen is open'
          : 'Location not found yet. Turn on GPS if you can.',
    ),
    const SizedBox(height: 16),
    if (i.shareUrl.isNotEmpty) ...[
      Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: () => _shareOnWhatsApp(i),
              icon: const Icon(Icons.send_rounded, size: 20),
              label: const Text('WhatsApp'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _copyLink(i),
              icon: const Icon(Icons.link, size: 20),
              label: const Text('Copy link'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      const Text(
        'Anyone with this link can follow you on a map until you are safe.',
        textAlign: TextAlign.center,
        style: AppText.bodySm,
      ),
      const SizedBox(height: 20),
    ],
    const Text('What is the problem?', style: AppText.labelLg),
    const Text(
      'Only our team sees your answer, nobody else on the ride.',
      style: AppText.bodySm,
    ),
    const SizedBox(height: 10),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (code, label) in const [
          ('DRIVER', 'The driver'),
          ('PASSENGER', 'Another passenger'),
          ('OUTSIDE', 'Someone outside'),
          ('ACCIDENT', 'Accident'),
          ('HEALTH', 'Health'),
        ])
          ChoiceChip(
            label: Text(label),
            selected: i.problem == code,
            showCheckmark: false,
            selectedColor: AppColors.error,
            backgroundColor: Colors.white,
            side: const BorderSide(color: AppColors.surfaceHigh),
            labelStyle: AppText.labelMd.copyWith(
              color: i.problem == code ? Colors.white : AppColors.onSurface,
            ),
            padding: const EdgeInsets.all(10),
            onSelected: (_) => _setProblem(i, code),
          ),
      ],
    ),
  ];

  Widget _fact(bool ok, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
    child: Row(
      children: [
        Icon(
          ok ? Icons.check_circle : Icons.error_outline,
          size: 20,
          color: ok ? AppColors.secondary : AppColors.error,
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: AppText.bodyMd)),
      ],
    ),
  );

  Widget _callRow(IconData icon, String label, String number) => LinkRow(
    icon: icon,
    title: label,
    subtitle: Text(number),
    trailing: const Icon(Icons.call, color: AppColors.primary),
    onTap: () => callNumber(context, number),
  );
}
