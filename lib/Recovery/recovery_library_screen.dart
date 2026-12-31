import 'dart:async';

import 'package:flutter/material.dart';

import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/edge_text_button.dart';
import '../widgets/empty_state.dart';
import '../widgets/guide_dialog.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/recovery_lesson_card.dart';
import 'library_filter.dart';
import 'open_guided_session.dart';
import 'recovery_data.dart';

/// The sessions of one library that take about the same time.
class SessionGroup {
  final String title;
  final List<GuidedSession> sessions;

  const SessionGroup(this.title, this.sessions);

  /// Groups [sessions] by length, because the time a person has is what decides
  /// between them. Empty groups are left out.
  static List<SessionGroup> byLength(Iterable<GuidedSession> sessions) {
    final sorted = shortestFirst(sessions);
    return [
      for (final length in SessionLength.values)
        SessionGroup(length.label, [
          for (final session in sorted)
            if (length.contains(session)) session,
        ]),
      SessionGroup('Length not available', [
        for (final session in sorted)
          if (session.minutes == null) session,
      ]),
    ].where((group) => group.sessions.isNotEmpty).toList(growable: false);
  }

  /// Orders [sessions] by length and equal lengths by title. A video without a
  /// length comes last.
  static List<GuidedSession> shortestFirst(Iterable<GuidedSession> sessions) =>
      sessions.toList()..sort((a, b) {
        final byLength = (a.minutes ?? 1 << 30).compareTo(b.minutes ?? 1 << 30);
        return byLength != 0 ? byLength : a.title.compareTo(b.title);
      });
}

/// A library of guided videos, shared by speech and movement.
class RecoveryLibraryScreen extends StatefulWidget {
  final PracticeKind kind;
  final String title;
  final String guideTitle;
  final String guideBody;
  final Map<String, List<String>> catalog;
  final int Function(String videoId) sessionCountForVideo;

  /// Whether Motion Coach has an exercise of a video.
  final bool Function(String videoId)? hasMotionCoach;

  const RecoveryLibraryScreen({
    super.key,
    required this.kind,
    required this.title,
    required this.guideTitle,
    required this.guideBody,
    required this.catalog,
    required this.sessionCountForVideo,
    this.hasMotionCoach,
  });

  @override
  State<RecoveryLibraryScreen> createState() => _RecoveryLibraryScreenState();
}

class _RecoveryLibraryScreenState extends State<RecoveryLibraryScreen> {
  final singleton = Singleton();
  final TextEditingController _search = TextEditingController();

  late final List<GuidedSession> _sessions = [
    for (final MapEntry(:key, :value) in widget.catalog.entries)
      GuidedSession.fromCatalog(key, widget.kind, value),
  ];

  LibraryFilter _filter = const LibraryFilter();
  late Map<String, int> _counts = _readCounts();
  late int _version;

  @override
  void initState() {
    super.initState();
    _version = singleton.healthDataVersion;
    singleton.addListener(_onSingletonUpdate);
  }

  @override
  void dispose() {
    singleton.removeListener(_onSingletonUpdate);
    _search.dispose();
    super.dispose();
  }

  Map<String, int> _readCounts() => {
    for (final videoId in widget.catalog.keys)
      videoId: widget.sessionCountForVideo(videoId),
  };

  void _onSingletonUpdate() {
    if (!mounted || singleton.healthDataVersion == _version) return;
    setState(() {
      _version = singleton.healthDataVersion;
      _counts = _readCounts();
    });
  }

  void _filterBy(LibraryFilter filter) => setState(() => _filter = filter);

  void _showAll() {
    HapticUtils.selectionClick();
    _search.clear();
    _filterBy(const LibraryFilter());
  }

  Future<void> _openFilters() => showLibraryFilters(
    context,
    sessions: _sessions,
    filter: _filter,
    onChanged: _filterBy,
  );

  void _showGuide() => showGuideDialog(
    context,
    icon: widget.kind.icon,
    title: widget.guideTitle,
    body: widget.guideBody,
    footnote: youTubeNotice,
  );

  /// The headings and the videos to show, in order.
  ///
  /// A filter or a search leaves out the headings by length, because they would
  /// only repeat it.
  List<Object> _itemsOf(List<GuidedSession> shown) {
    final talks = shown.where((session) => session.isTalk);
    final practice = shown.where((session) => !session.isTalk);
    if (widget.kind == PracticeKind.speech) {
      return [
        if (practice.isNotEmpty) ...[
          const SectionHeading(
            title: 'Practice sessions',
            description:
                'LSVT LOUD and SPEAK OUT! are speech therapy programs for '
                "people with Parkinson's.",
          ),
          ...SessionGroup.shortestFirst(practice),
        ],
        if (talks.isNotEmpty) ...[
          const SectionHeading(
            title: 'Learn about speech',
            description: "These videos don't count toward your weekly goal.",
          ),
          ...SessionGroup.shortestFirst(talks),
        ],
      ];
    }
    if (_filter.isActive) return SessionGroup.shortestFirst(shown);
    return [
      for (final group in SessionGroup.byLength(shown)) ...[
        SectionHeading(title: group.title),
        ...group.sessions,
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final shown = _sessions.where(_filter.matches).toList();
    final items = _itemsOf(shown);
    return AppPage(
      title: widget.title,
      actions: [
        GlassIconButton(
          icon: AppIcons.info,
          tooltip: widget.guideTitle,
          onPressed: _showGuide,
        ),
      ],
      // AppPage reports the extent of its bar through MediaQuery, so the
      // padding needs a context below the page.
      body: Builder(
        builder: (context) => PageScroll.builder(
          physics: const BouncingScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          itemCount: items.length + (_filter.isActive ? 2 : 1),
          itemBuilder: (context, index) {
            if (index == 0) return _header(context, shown.length);
            if (index > items.length) return _end(hasVideos: shown.isNotEmpty);
            return switch (items[index - 1]) {
              final GuidedSession session => RecoveryLessonCard(
                session: session,
                sessionCount: _counts[session.videoId] ?? 0,
                worksWithCoach:
                    widget.hasMotionCoach?.call(session.videoId) ?? false,
                onStart: () => unawaited(openGuidedSession(context, session)),
              ),
              final heading => Padding(
                padding: EdgeInsets.only(
                  top: index > 1
                      ? AppSpace.s6
                      : widget.kind == PracticeKind.speech
                      ? AppSpace.s4
                      : AppSpace.s2,
                  bottom: AppSpace.s1,
                ),
                child: heading as Widget,
              ),
            };
          },
        ),
      ),
    );
  }

  Widget _header(BuildContext context, int count) {
    final large = usesLargeText(context);
    final hasFilters = widget.kind == PracticeKind.movement;
    final name = hasFilters ? 'Search movement videos' : 'Search speech videos';
    final choices = _filter.choices;
    final shown = Semantics(
      container: true,
      liveRegion: true,
      // The page itself says so below. A screen reader hears it right away.
      label: count == 0 ? 'No matching videos' : null,
      child: FactsLine.lines([
        if (count > 0) videoCount(count),
        if (choices.isNotEmpty) choices.join(', '),
      ]),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The hint names the field until it goes away with the first letter.
        Semantics(
          label: _filter.words.isEmpty ? null : name,
          child: TextField(
            controller: _search,
            onChanged: (words) => _filterBy(_filter.withWords(words)),
            textInputAction: TextInputAction.search,
            style: Theme.of(context).textTheme.bodyLarge,
            decoration: InputDecoration(
              hintText: large ? 'Search' : name,
              prefixIcon: const Icon(AppIcons.search),
              suffixIcon: _filter.words.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(AppIcons.close, size: 20),
                      onPressed: () {
                        _search.clear();
                        _filterBy(_filter.withWords(''));
                      },
                    ),
            ),
          ),
        ),
        if (hasFilters)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.s1),
            child: large
                // The two share a line where they fit into one.
                ? Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpace.s3,
                    runSpacing: AppSpace.s2,
                    children: [
                      shown,
                      _filterButton(isLarge: large, count: choices.length),
                    ],
                  )
                : AdaptiveRow(
                    trailing: _filterButton(
                      isLarge: large,
                      count: choices.length,
                    ),
                    child: shown,
                  ),
          )
        else if (_filter.hasWords)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.s3),
            child: shown,
          ),
      ],
    );
  }

  Widget _filterButton({required bool isLarge, required int count}) {
    final text = count == 0 ? 'Filters' : 'Filters ($count)';
    final spoken = count == 0 ? 'Filters' : 'Filters, $count selected';
    void open() => unawaited(_openFilters());
    return isLarge
        ? ModernButton(
            text: text,
            semanticLabel: spoken,
            isOutlined: true,
            onPressed: open,
          )
        : EdgeTextButton(
            text: text,
            semanticLabel: spoken,
            icon: AppIcons.adjust,
            onPressed: open,
          );
  }

  /// The way back to every video, because a person can forget that a filter is on.
  Widget _end({required bool hasVideos}) {
    final all = 'Show all ${videoCount(_sessions.length)}';
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s6),
      child: hasVideos
          ? ModernButton(text: all, isOutlined: true, onPressed: _showAll)
          : EmptyState(
              title: 'No matching videos',
              body: switch ((_filter.hasWords, _filter.choices.isNotEmpty)) {
                (true, false) => 'Try a different search.',
                (false, _) => 'Try removing some filters.',
                _ => 'Try a different search or remove some filters.',
              },
              actionLabel: all,
              onAction: _showAll,
            ),
    );
  }
}
