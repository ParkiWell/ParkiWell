import 'package:flutter/material.dart';

import '../community/community_widgets.dart' show ChoicePill;
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/canvas_rows.dart';
import '../widgets/empty_state.dart';
import '../widgets/guide_dialog.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/recovery_lesson_card.dart';
import 'recovery_data.dart';

/// A range of session lengths. The sections of a library and its filter use the
/// same ranges.
enum SessionLength {
  short('Under 15 minutes', 'Under 15 min', 0, 15),
  medium('15–30 minutes', '15–30 min', 15, 31),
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

  /// Groups [sessions] by length, shortest first, because the time a person
  /// has is what decides between them. Empty groups are left out.
  static List<SessionGroup> byLength(Iterable<GuidedSession> sessions) {
    final sorted = sessions.toList()
      ..sort((a, b) => (a.minutes ?? 999).compareTo(b.minutes ?? 999));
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
}

/// A library of guided sessions, shared by speech and movement.
class RecoveryLibraryScreen extends StatefulWidget {
  final PracticeKind kind;
  final String title;

  /// What the sessions practice, in one sentence.
  final String description;
  final String guideTitle;
  final String guideBody;
  final Map<String, List<String>> catalog;
  final int Function(String videoId) sessionCountForVideo;
  final String? Function(String videoId)? badgeLabelForVideo;

  /// Tour target on the first session.
  final GlobalKey? firstCardKey;

  const RecoveryLibraryScreen({
    super.key,
    required this.kind,
    required this.title,
    required this.description,
    required this.guideTitle,
    required this.guideBody,
    required this.catalog,
    required this.sessionCountForVideo,
    this.badgeLabelForVideo,
    this.firstCardKey,
  });

  @override
  State<RecoveryLibraryScreen> createState() => _RecoveryLibraryScreenState();
}

class _RecoveryLibraryScreenState extends State<RecoveryLibraryScreen> {
  final singleton = Singleton();

  late final List<GuidedSession> _sessions = [
    for (final MapEntry(:key, :value) in widget.catalog.entries)
      GuidedSession.fromCatalog(key, widget.kind, value),
  ];

  /// Null shows every length.
  SessionLength? _length;
  bool _chairOnly = false;

  /// The headings and sessions in the order shown.
  late List<Object> _items = _readItems();

  List<Object> _readItems() => [
    for (final group in SessionGroup.byLength(
      _sessions.where((session) {
        if (_chairOnly && !session.usesChair) return false;
        final length = _length;
        if (length == null) return true;
        final minutes = session.minutes;
        return minutes != null && length.contains(minutes);
      }),
    )) ...[group.title, ...group.sessions],
  ];
  late Map<String, int> _counts = _readCounts();
  late int _version = singleton.healthDataVersion;

  @override
  void initState() {
    super.initState();
    singleton.addListener(_onSingletonUpdate);
  }

  @override
  void dispose() {
    singleton.removeListener(_onSingletonUpdate);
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

  void _filter({required SessionLength? length, required bool chairOnly}) {
    HapticUtils.selectionClick();
    setState(() {
      _length = length;
      _chairOnly = chairOnly;
      _items = _readItems();
    });
  }

  void _showGuide() => showGuideDialog(
    context,
    icon: widget.kind.icon,
    title: widget.guideTitle,
    body: widget.guideBody,
    footnote: 'Each session page lists the source of its video.',
  );

  void _open(GuidedSession session) {
    singleton.setCurrentUrl(session.videoId);
    Navigator.pushNamed(context, session.playerRoute);
  }

  @override
  Widget build(BuildContext context) {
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
        builder: (context) => ListView.builder(
          physics: const BouncingScrollPhysics(),
          padding: pagePadding(context),
          itemCount: _items.isEmpty ? 2 : _items.length + 1,
          itemBuilder: _buildItem,
        ),
      ),
    );
  }

  Widget _buildItem(BuildContext context, int index) {
    final textTheme = Theme.of(context).textTheme;
    if (index == 0) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.description,
            style: textTheme.bodyLarge?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpace.s4),
          _buildFilters(),
        ],
      );
    }
    if (_items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: AppSpace.section),
        child: EmptyState(
          title: 'No matching sessions',
          body: 'No session matches both filters.',
          actionLabel: 'Show all sessions',
          isPrimary: false,
          onAction: () => _filter(length: null, chairOnly: false),
        ),
      );
    }
    return switch (_items[index - 1]) {
      final GuidedSession session => KeyedSubtree(
        // The first item is a heading, and the first session follows it.
        key: index == 2 ? widget.firstCardKey : null,
        child: RecoveryLessonCard(
          session: session,
          sessionCount: _counts[session.videoId] ?? 0,
          badgeLabel: widget.badgeLabelForVideo?.call(session.videoId),
          onStart: () => _open(session),
        ),
      ),
      final heading => Padding(
        padding: EdgeInsets.only(
          top: index == 1 ? AppSpace.s6 : AppSpace.section,
          bottom: AppSpace.s1,
        ),
        child: CanvasHeading(title: '$heading'),
      ),
    };
  }

  /// One length at a time, and the sessions with a chair. A second tap on a
  /// filter removes it. The catalog names a chair only for some movement
  /// sessions and says nothing about standing, so there is no standing filter.
  Widget _buildFilters() => Semantics(
    container: true,
    explicitChildNodes: true,
    label: 'Filter sessions',
    child: Wrap(
      spacing: AppSpace.s2,
      runSpacing: AppSpace.s2,
      children: [
        for (final length in SessionLength.values)
          ChoicePill(
            label: length.shortLabel,
            selected: _length == length,
            onTap: () => _filter(
              length: _length == length ? null : length,
              chairOnly: _chairOnly,
            ),
          ),
        if (_sessions.any((session) => session.usesChair))
          ChoicePill(
            label: 'Seated or chair',
            selected: _chairOnly,
            onTap: () => _filter(length: _length, chairOnly: !_chairOnly),
          ),
      ],
    ),
  );
}
