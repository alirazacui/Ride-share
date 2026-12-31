import '../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../core/widgets/brand_bar.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/appear_in.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/stars.dart';
import '../data/ratings_repository.dart';

/// The ratings a driver or passenger received.
class ReviewsScreen extends StatefulWidget {
  const ReviewsScreen({
    super.key,
    required this.userId,
    required this.title,
    required this.asDriver,
    required this.rating,
    required this.count,
  });

  static const routeName = '/reviews';

  final int userId;
  final String title;
  final bool asDriver;
  final double rating;
  final int count;

  Future<void> open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: routeName),
      builder: (_) => this,
    ),
  );

  @override
  State<ReviewsScreen> createState() => _ReviewsScreenState();
}

class _ReviewsScreenState extends State<ReviewsScreen> {
  final _reviews = <Review>[];
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _more();
  }

  Future<void> _more() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (items, hasMore) = await context.read<RatingsRepository>().reviews(
        widget.userId,
        asDriver: widget.asDriver,
        page: _page + 1,
      );
      if (!mounted) return;
      _reviews.addAll(items);
      _page++;
      _hasMore = hasMore;
    } on ApiException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _refresh() async {
    if (_loading) return;
    try {
      final (items, hasMore) = await context.read<RatingsRepository>().reviews(
        widget.userId,
        asDriver: widget.asDriver,
        page: 1,
      );
      if (!mounted) return;
      setState(() {
        _reviews
          ..clear()
          ..addAll(items);
        _page = 1;
        _hasMore = hasMore;
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: BrandBar(title: widget.title),
    body: RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.count > 0)
            Row(
              children: [
                Text(
                  widget.rating.toStringAsFixed(1),
                  style: AppText.headlineLgMobile.copyWith(fontSize: 44),
                ),
                const SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Stars(widget.rating.round(), size: 22),
                    Text(
                      '${widget.count} rating${widget.count == 1 ? '' : 's'}',
                      style: AppText.bodyMd,
                    ),
                  ],
                ),
              ],
            ),
          const SizedBox(height: 16),
          for (final (i, r) in _reviews.indexed)
            AppearIn(
              key: ObjectKey(r),
              index: i,
              child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: AppColors.softShadow,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Stars(r.score),
                        const Spacer(),
                        Text(Formatters.day(r.at), style: AppText.bodySm),
                      ],
                    ),
                    if (r.comment.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text.asIs(r.comment, style: AppText.bodyMd),
                    ],
                  ],
                ),
              ),
            ),
          if (_error != null)
            ErrorBanner(_error!, actionLabel: 'Retry', onAction: _more)
          else if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_reviews.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                widget.count == 0
                    ? 'No ratings yet. They appear here after finished rides.'
                    : 'No written reviews yet.',
                textAlign: TextAlign.center,
                style: AppText.bodyMd.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
            )
          else if (_hasMore)
            OutlinedButton(onPressed: _more, child: const Text('Show more')),
        ],
      ),
    ),
  );
}
