import 'package:flutter/material.dart';

import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart';
import '../widgets/canvas_rows.dart';
import '../widgets/guide_dialog.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/recovery_lesson_card.dart';
import 'recovery_data.dart';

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
    List<GuidedSession> between(int from, int to) => [
      for (final session in sorted)
        if (session.minutes case final minutes?
            when minutes >= from && minutes < to)
          session,
    ];
    return [
      SessionGroup('Under 15 minutes', between(0, 15)),
      SessionGroup('15–30 minutes', between(15, 31)),
      SessionGroup('Over 30 minutes', between(31, 1 << 30)),
      SessionGroup('Length not listed', [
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

  /// The headings and sessions in the order shown.
  late final List<Object> _items = [
    for (final group in SessionGroup.byLength([
      for (final MapEntry(:key, :value) in widget.catalog.entries)
        GuidedSession.fromCatalog(key, widget.kind, value),
    ])) ...[group.title, ...group.sessions],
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
          itemCount: _items.length + 1,
          itemBuilder: _buildItem,
        ),
      ),
    );
  }

  Widget _buildItem(BuildContext context, int index) {
    final textTheme = Theme.of(context).textTheme;
    if (index == 0) {
      return Text(
        widget.description,
        style: textTheme.bodyLarge?.copyWith(
          color: context.colors.textSecondary,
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
}
