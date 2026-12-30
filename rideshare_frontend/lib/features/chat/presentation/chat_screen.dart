import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/error_banner.dart';
import '../data/chat_repository.dart';

/// One-to-one chat between the driver and a passenger.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.bookingId,
    required this.asDriver,
    this.name = '',
  });

  static const routeName = '/chat';

  /// How often new messages are fetched while the chat is open.
  static const interval = Duration(seconds: 4);

  /// The chat on screen, so its messages do not also show a banner.
  static int? openBookingId;

  final int bookingId;

  /// The user is the driver of this ride.
  final bool asDriver;

  /// The other person, if already known.
  final String name;

  Future<void> open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: routeName),
      builder: (_) => this,
    ),
  );

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final _text = TextEditingController();
  Timer? _timer;
  List<ChatMessage>? _messages;
  late String _name = widget.name;
  int _seenUpTo = 0;
  bool _hasMore = false;
  bool _canSend = true;
  bool _fetching = false;
  bool _loadingOlder = false;
  bool _sending = false;
  String? _error;

  ChatRepository get _repo => context.read<ChatRepository>();

  @override
  void initState() {
    super.initState();
    ChatScreen.openBookingId = widget.bookingId;
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    if (ChatScreen.openBookingId == widget.bookingId) {
      ChatScreen.openBookingId = null;
    }
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _start() {
    _timer ??= Timer.periodic(ChatScreen.interval, (_) => _fetch());
    _fetch();
  }

  /// Fetching marks messages as read, so stop while nobody looks.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ChatScreen.openBookingId = widget.bookingId;
      _start();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      ChatScreen.openBookingId = null;
      _timer?.cancel();
      _timer = null;
    }
  }

  /// Everything newer than what is shown.
  Future<void> _fetch() async {
    if (_fetching || !mounted) return;
    _fetching = true;
    final known = _messages;
    try {
      final page = await _repo.messages(
        widget.bookingId,
        asDriver: widget.asDriver,
        after: known == null || known.isEmpty ? null : known.last.id,
      );
      if (!mounted) return;
      setState(() {
        if (known == null || known.isEmpty || page.hasMore) {
          // First time, or so much is new that a gap would be left.
          _hasMore = page.hasMore;
          _messages = const [];
        }
        _name = page.other;
        _canSend = page.canSend;
        _seenUpTo = page.seenUpTo;
        _add(page.messages);
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      _fetching = false;
    }
  }

  /// Keeps the order when earlier messages are loaded.
  void _add(List<ChatMessage> more) {
    final all = {
      for (final m in [...?_messages, ...more]) m.id: m,
    };
    _messages = all.values.toList()..sort((a, b) => a.id.compareTo(b.id));
  }

  Future<void> _older() async {
    setState(() => _loadingOlder = true);
    try {
      final page = await _repo.messages(
        widget.bookingId,
        asDriver: widget.asDriver,
        before: _messages!.first.id,
      );
      if (!mounted) return;
      setState(() {
        _hasMore = page.hasMore;
        _add(page.messages);
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _send(String text, {bool typed = true}) async {
    text = text.trim();
    if (text.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await _repo.send(widget.bookingId, text, asDriver: widget.asDriver);
      if (!mounted) return;
      if (typed) _text.clear();
      // Shown by fetching it, together with what the other person wrote
      // meanwhile: adding only mine would skip theirs.
      while (_fetching) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await _fetch();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message); // the text stays
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = _messages;
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _name.isEmpty ? 'Chat' : _name,
              overflow: TextOverflow.ellipsis,
              style: AppText.headlineSm,
            ),
            Text(
              widget.asDriver ? 'Your passenger' : 'Your driver',
              style: AppText.bodySm,
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: messages == null
                  ? Center(
                      child: _error == null
                          ? const CircularProgressIndicator()
                          : const SizedBox.shrink(),
                    )
                  : messages.isEmpty
                  ? _empty()
                  : _list(messages),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: ErrorBanner(
                  _error!,
                  actionLabel: messages == null ? 'Retry' : null,
                  onAction: messages == null ? _fetch : null,
                ),
              ),
            if (_canSend && messages != null)
              _composer()
            else if (!_canSend)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('This chat is closed.', style: AppText.bodyMd),
              ),
          ],
        ),
      ),
    );
  }

  Widget _empty() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          const Icon(
            Icons.chat_bubble_outline,
            size: 48,
            color: AppColors.secondary,
          ),
          const SizedBox(height: 12),
          Text(
            _name.isEmpty
                ? 'Say hello'
                : 'Say hello to ${_name.split(' ').first}',
            style: AppText.headlineSm,
          ),
          const SizedBox(height: 4),
          const Text(
            'Agree where to meet. Our team can read this chat if there is a '
            'problem with the ride.',
            textAlign: TextAlign.center,
            style: AppText.bodyMd,
          ),
        ],
      ),
    ),
  );

  Widget _list(List<ChatMessage> messages) {
    final lastMine = messages.lastWhere(
      (m) => m.isMine,
      orElse: () => messages.last,
    );
    // Reversed: opens at the newest message and stays there.
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      itemCount: messages.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == messages.length) {
          return TextButton(
            onPressed: _loadingOlder ? null : _older,
            child: Text(_loadingOlder ? 'Loading…' : 'Earlier messages'),
          );
        }
        final i = messages.length - 1 - index;
        final m = messages[i];
        final newDay = i == 0 || !DateUtils.isSameDay(messages[i - 1].at, m.at);
        return Column(
          key: ValueKey(m.id),
          children: [
            if (newDay)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(Formatters.day(m.at), style: AppText.bodySm),
              ),
            _Bubble(
              m,
              asDriver: widget.asDriver,
              receipt: m.isMine && m.id == lastMine.id
                  ? (m.id <= _seenUpTo ? 'Read' : 'Sent')
                  : null,
            ),
          ],
        );
      },
    );
  }

  Widget _composer() {
    final quick = widget.asDriver
        ? const ['I am on my way', 'I have arrived', 'Running 5 minutes late']
        : const [
            'I am at the pickup',
            'Where are you?',
            'Running 5 minutes late',
          ];
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final text in quick)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(
                      label: Text(text),
                      onPressed: _sending
                          ? null
                          : () => _send(text, typed: false),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 1000,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.send,
                  onSubmitted: _send,
                  decoration: const InputDecoration(
                    hintText: 'Write a message',
                    counterText: '',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Send',
                constraints: const BoxConstraints.tightFor(
                  width: 52,
                  height: 52,
                ),
                onPressed: _sending ? null : () => _send(_text.text),
                icon: const Icon(Icons.send_rounded),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.message, {required this.asDriver, this.receipt});

  final ChatMessage message;
  final bool asDriver;

  /// "Sent" or "Read", under my newest message only.
  final String? receipt;

  @override
  Widget build(BuildContext context) {
    final mine = message.isMine;
    final ink = mine ? Colors.white : AppColors.onSurface;
    final faint = mine ? AppColors.secondaryContainer : AppColors.textSecondary;
    const round = Radius.circular(18), sharp = Radius.circular(4);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Column(
        crossAxisAlignment: mine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.78,
            ),
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.fromLTRB(14, 9, 14, 8),
            decoration: BoxDecoration(
              color: mine ? AppColors.primary : Colors.white,
              borderRadius: BorderRadius.only(
                topLeft: round,
                topRight: round,
                bottomLeft: mine ? round : sharp,
                bottomRight: mine ? sharp : round,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (message.isBroadcast)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.campaign_outlined, size: 16, color: faint),
                        const SizedBox(width: 4),
                        Text(
                          'To several passengers',
                          style: AppText.bodySm.copyWith(color: faint),
                        ),
                      ],
                    ),
                  ),
                Text(message.text, style: AppText.bodyMd.copyWith(color: ink)),
                Text(
                  Formatters.time(message.at),
                  style: AppText.bodySm.copyWith(color: faint),
                ),
              ],
            ),
          ),
          if (receipt != null) Text(receipt!, style: AppText.bodySm),
        ],
      ),
    );
  }
}
