import 'dart:async';

import 'package:flutter/material.dart';

import '../community/community_widgets.dart' show ChoicePill;
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_modal.dart';
import '../widgets/app_page.dart';
import '../widgets/empty_state.dart';
import '../widgets/guide_dialog.dart';
import '../widgets/labeled_field.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/recovery_lesson_card.dart';
import '../widgets/sheet_frame.dart';
import 'open_guided_session.dart';
import 'recovery_data.dart';

/// A range of session lengths. The sections of a library and its filter use the
/// same ranges.
enum SessionLength {
  short('Under 15 minutes', 'Under 15 min', 0, 15),
  medium('15 to 30 minutes', '15 to 30 min', 15, 31),
  long('Over 30 minutes', 'Over 30 min', 31, 1 << 30);

  const SessionLength(this.label, this.shortLabel, this._from, this._to);

  final String label;

  /// The label of the filter.
  final String shortLabel;
  final int _from;
  final int _to;

  bool contains(int minutes) => minutes >= _from && minutes < _to;
}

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
            if (session.minutes case final minutes?
                when length.contains(minutes))
              session,
        ]),
      SessionGroup('Duration unavailable', [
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

/// What a person looks for in a library. Every part narrows the list.
class LibraryFilter {
  const LibraryFilter({
    this.words = '',
    this.length,
    this.chairOnly = false,
    this.coachOnly = false,
  });

  final String words;

  /// Null shows every length.
  final SessionLength? length;
  final bool chairOnly;
  final bool coachOnly;

  /// The chosen filters in words.
  List<String> get labels => [
    if (words.trim().isNotEmpty) '"${words.trim()}"',
    ?length?.shortLabel,
    if (chairOnly) 'Seated or chair',
    if (coachOnly) 'Motion Coach available',
  ];

  bool get isActive => labels.isNotEmpty;

  /// Finds each word of the search in the title, the description, or the source.
  bool matches(GuidedSession session, {required bool hasCoach}) {
    if (chairOnly && !session.usesChair) return false;
    if (coachOnly && !hasCoach) return false;
    if (length case final length?) {
      final minutes = session.minutes;
      if (minutes == null || !length.contains(minutes)) return false;
    }
    final text = '${session.title} ${session.description} ${session.source}'
        .toLowerCase();
    return words
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .every((word) => text.contains(word));
  }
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

  bool _hasCoach(GuidedSession session) =>
      widget.hasMotionCoach?.call(session.videoId) ?? false;

  void _clear() {
    HapticUtils.selectionClick();
    _search.clear();
    setState(() => _filter = const LibraryFilter());
  }

  void _showGuide() => showGuideDialog(
    context,
    icon: widget.kind.icon,
    title: widget.guideTitle,
    body: widget.guideBody,
    footnote: 'Each session page lists the source of its video.',
  );

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final session in _sessions)
        if (_filter.matches(session, hasCoach: _hasCoach(session))) session,
    ];
    final talks = shown.where((session) => session.isTalk);
    final items = <Object>[
      for (final group in SessionGroup.byLength(
        shown.where((session) => !session.isTalk),
      )) ...[SectionHeading(title: group.title), ...group.sessions],
      if (talks.isNotEmpty) ...[
        const SectionHeading(
          title: 'Learn about speech',
          description:
              "Talks and introductions. They don't count toward your weekly "
              'goal.',
        ),
        ...SessionGroup.shortestFirst(talks),
      ],
    ];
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
          itemCount: items.length + 1,
          itemBuilder: (context, index) => index == 0
              ? _header(context, shown.length)
              : switch (items[index - 1]) {
                  final GuidedSession session => RecoveryLessonCard(
                    session: session,
                    sessionCount: _counts[session.videoId] ?? 0,
                    badgeLabel: _hasCoach(session)
                        ? 'Motion Coach available'
                        : null,
                    onStart: () =>
                        unawaited(openGuidedSession(context, session)),
                  ),
                  final heading => Padding(
                    padding: EdgeInsets.only(
                      top: index == 1 ? AppSpace.s6 : AppSpace.section,
                      bottom: AppSpace.s1,
                    ),
                    child: heading as Widget,
                  ),
                },
        ),
      ),
    );
  }

  Widget _header(BuildContext context, int count) {
    final large = usesLargeText(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LabeledField(
          label: 'Search',
          child: TextField(
            controller: _search,
            onChanged: (words) => _change(words: words),
            textInputAction: TextInputAction.search,
            style: Theme.of(context).textTheme.bodyLarge,
            decoration: InputDecoration(
              hintText: large ? null : 'Title, topic, or source',
              prefixIcon: const Icon(AppIcons.search),
              suffixIcon: _filter.words.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(AppIcons.close, size: 20),
                      onPressed: () {
                        _search.clear();
                        _change(words: '');
                      },
                    ),
            ),
          ),
        ),
        const SizedBox(height: AppSpace.s3),
        // As pills, the filters would fill a small phone with large text.
        if (large)
          ModernButton(
            text: 'Filters',
            isOutlined: true,
            onPressed: () => unawaited(_openFilters()),
          )
        else
          _pills(_change),
        if (_filter.isActive) ...[
          const SizedBox(height: AppSpace.s3),
          AdaptiveRow(
            trailing: TextActionButton(
              text: 'Clear filters',
              onPressed: _clear,
            ),
            child: Semantics(
              container: true,
              liveRegion: true,
              child: MetadataLine([
                count == 1 ? '1 video' : '$count videos',
                ..._filter.labels,
              ]),
            ),
          ),
        ],
        if (count == 0)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.s6),
            child: EmptyState(
              title: 'No matching videos',
              body: 'Try another word or fewer filters.',
              actionLabel: 'Show all videos',
              isPrimary: false,
              onAction: _clear,
            ),
          ),
      ],
    );
  }

  void _change({
    String? words,
    SessionLength? Function()? length,
    bool? chairOnly,
    bool? coachOnly,
  }) => setState(
    () => _filter = LibraryFilter(
      words: words ?? _filter.words,
      length: length == null ? _filter.length : length(),
      chairOnly: chairOnly ?? _filter.chairOnly,
      coachOnly: coachOnly ?? _filter.coachOnly,
    ),
  );

  Future<void> _openFilters() => showAppSheet<void>(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (context, setSheetState) => SheetFrame(
        title: 'Filters',
        action: ModernButton(
          text: 'Show videos',
          onPressed: () => Navigator.pop(context),
        ),
        child: SingleChildScrollView(
          child: _pills(({length, chairOnly, coachOnly}) {
            _change(length: length, chairOnly: chairOnly, coachOnly: coachOnly);
            setSheetState(() {});
          }),
        ),
      ),
    ),
  );

  /// One length at a time, and what the catalog knows about the sessions. A
  /// second tap on a filter removes it. A filter that no session matches is left
  /// out. The catalog says nothing about standing, so there is no such filter.
  Widget _pills(
    void Function({
      SessionLength? Function()? length,
      bool? chairOnly,
      bool? coachOnly,
    })
    change,
  ) => Semantics(
    container: true,
    explicitChildNodes: true,
    label: 'Filter videos',
    child: Wrap(
      spacing: AppSpace.s2,
      runSpacing: AppSpace.s2,
      children: [
        for (final length in SessionLength.values)
          if (_sessions.any(
            (session) => length.contains(session.minutes ?? -1),
          ))
            _pill(
              length.shortLabel,
              isSelected: _filter.length == length,
              onTap: () => change(
                length: () => _filter.length == length ? null : length,
              ),
            ),
        if (_sessions.any((session) => session.usesChair))
          _pill(
            'Seated or chair',
            isSelected: _filter.chairOnly,
            onTap: () => change(chairOnly: !_filter.chairOnly),
          ),
        if (_sessions.any(_hasCoach))
          _pill(
            'Motion Coach available',
            isSelected: _filter.coachOnly,
            onTap: () => change(coachOnly: !_filter.coachOnly),
          ),
      ],
    ),
  );

  static Widget _pill(
    String label, {
    required bool isSelected,
    required VoidCallback onTap,
  }) => ChoicePill(
    label: label,
    selected: isSelected,
    onTap: () {
      HapticUtils.selectionClick();
      onTap();
    },
  );
}
