import 'package:flutter/material.dart';

import '../settings/community_privacy_page.dart';
import '../settings/settings_widgets.dart' show CanvasRow, openSettingsPage;
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_modal.dart';
import '../widgets/choice_row.dart';
import '../widgets/labeled_field.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;
import '../widgets/modern_button.dart';
import '../widgets/sheet_frame.dart';
import 'community_feed_controller.dart';
import 'community_models.dart';
import 'community_widgets.dart';

/// Opens search, topics, order, and the way to the blocked members. Each change
/// applies to the feed at once.
Future<void> showFeedFilterSheet(
  BuildContext context,
  CommunityFeedController feed,
) {
  HapticUtils.lightImpact();
  return showAppSheet<void>(
    context: context,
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
          action: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (count == 0 && !feed.isSearching) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(
                    feed.searchedLoadedOnly
                        ? "Couldn't search all posts. None of the loaded posts "
                              'match.'
                        : feed.hidesPosts
                        ? 'No posts match these filters.'
                        : 'There are no posts to filter yet.',
                    textAlign: TextAlign.center,
                    style: textTheme.bodyMedium,
                  ),
                ),
                const SizedBox(height: AppSpace.s3),
              ],
              ModernButton(
                text: switch (count) {
                  0 when !feed.isSearching => 'Show feed',
                  // The number is final only when every match is loaded.
                  _ when feed.isSearching || feed.hasMore => 'Show posts',
                  1 => 'Show 1 post',
                  _ => 'Show $count posts',
                },
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LabeledField(
                  label: 'Search posts',
                  child: TextField(
                    controller: _search,
                    onChanged: feed.search,
                    textInputAction: TextInputAction.search,
                    style: textTheme.bodyLarge,
                    decoration: InputDecoration(
                      hintText: usesLargeText(context)
                          ? null
                          : 'Words, topics, or members',
                      prefixIcon: const Icon(AppIcons.search),
                      suffixIcon: feed.query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(AppIcons.close, size: 20),
                              onPressed: () {
                                _search.clear();
                                feed.search('');
                              },
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpace.s6),
                ChoiceGroup<String?>(
                  title: 'Topic',
                  options: [
                    (null, 'All topics'),
                    for (final topic in postTopics) (topic, topicLabel(topic)),
                  ],
                  selected: feed.topic,
                  onSelected: (topic) {
                    HapticUtils.selectionClick();
                    feed.filterByTopic(topic);
                  },
                ),
                const SizedBox(height: AppSpace.s6),
                const SectionHeading(title: 'Sort by'),
                const SizedBox(height: AppSpace.heading),
                for (final sort in FeedSort.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpace.s2),
                    child: ChoiceRow(
                      label: sort.label,
                      selected: feed.sort == sort,
                      onTap: () {
                        HapticUtils.selectionClick();
                        feed.sortBy(sort);
                      },
                    ),
                  ),
                const SizedBox(height: 16),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Show only my posts', style: textTheme.bodyLarge),
                  value: feed.onlyMine,
                  onChanged: (value) {
                    HapticUtils.selectionClick();
                    feed.showOnlyMine(value);
                  },
                ),
                if (feed.hidesPosts)
                  TextActionButton(text: 'Clear filters', onPressed: _clear),
                if (feed.blockedMembers.isNotEmpty)
                  CanvasRow(
                    title: 'Blocked members',
                    subtitle: counted(feed.blockedMembers.length, 'member'),
                    onTap: () => openSettingsPage<void>(
                      context,
                      CommunityPrivacyPage(singleton: feed.singleton),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
