import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/modern_button.dart';
import '../widgets/sheet_frame.dart';
import 'community_feed_controller.dart';
import 'community_models.dart';
import 'community_widgets.dart';

/// Opens search, topics, order, and blocked members. Each change applies to
/// the feed at once.
Future<void> showFeedFilterSheet(
  BuildContext context,
  CommunityFeedController feed,
) {
  HapticUtils.lightImpact();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _FeedFilterSheet(feed: feed),
  );
}

class _FeedFilterSheet extends StatefulWidget {
  final CommunityFeedController feed;

  const _FeedFilterSheet({required this.feed});

  @override
  State<_FeedFilterSheet> createState() => _FeedFilterSheetState();
}

class _FeedFilterSheetState extends State<_FeedFilterSheet> {
  late final _search = TextEditingController(text: widget.feed.query);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clear() {
    HapticUtils.selectionClick();
    _search.clear();
    widget.feed.clearFilters();
  }

  @override
  Widget build(BuildContext context) {
    final feed = widget.feed;
    final textTheme = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: feed,
      builder: (context, _) {
        final count = feed.visiblePosts.length;
        return SheetFrame(
          title: 'Search and filter',
          action: ModernButton(
            text: count == 0
                ? 'No posts match'
                : 'Show $count ${count == 1 ? 'post' : 'posts'}',
            onPressed: () => Navigator.pop(context),
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _search,
                  onChanged: feed.search,
                  textInputAction: TextInputAction.search,
                  style: textTheme.bodyLarge,
                  decoration: InputDecoration(
                    hintText: 'Search posts',
                    prefixIcon: const Icon(AppIcons.search),
                    suffixIcon: feed.query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(AppIcons.close, size: 18),
                            onPressed: () {
                              _search.clear();
                              feed.search('');
                            },
                          ),
                  ),
                ),
                const SizedBox(height: 28),
                ChoiceGroup<String?>(
                  title: 'Topic',
                  options: [
                    (null, 'All'),
                    for (final topic in postTopics) (topic, topic),
                  ],
                  selected: feed.topic,
                  onSelected: (topic) {
                    HapticUtils.selectionClick();
                    feed.filterByTopic(topic);
                  },
                ),
                const SizedBox(height: 28),
                ChoiceGroup<FeedSort>(
                  title: 'Order',
                  options: [
                    for (final sort in FeedSort.values) (sort, sort.label),
                  ],
                  selected: feed.sort,
                  onSelected: (sort) {
                    HapticUtils.selectionClick();
                    feed.sortBy(sort);
                  },
                ),
                const SizedBox(height: 16),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Only my posts', style: textTheme.titleMedium),
                  value: feed.onlyMine,
                  onChanged: (value) {
                    HapticUtils.selectionClick();
                    feed.showOnlyMine(value);
                  },
                ),
                if (feed.hidesPosts)
                  TextButton(
                    onPressed: _clear,
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    child: const Text('Clear all filters'),
                  ),
                if (feed.blockedMembers.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  _BlockedMembers(feed: feed),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _BlockedMembers extends StatelessWidget {
  final CommunityFeedController feed;

  const _BlockedMembers({required this.feed});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text('Blocked members', style: textTheme.titleLarge),
        ),
        for (final MapEntry(key: id, value: name)
            in feed.blockedMembers.entries)
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSpace.control),
            child: Row(
              children: [
                Expanded(child: Text(name, style: textTheme.bodyLarge)),
                TextButton(
                  onPressed: () {
                    HapticUtils.lightImpact();
                    feed.unblock(id);
                  },
                  child: Semantics(
                    label: 'Unblock $name',
                    excludeSemantics: true,
                    child: const Text('Unblock'),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
