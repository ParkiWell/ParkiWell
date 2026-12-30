import 'dart:async';

import 'package:flutter/material.dart';

import '../services/app_logger.dart';
import '../services/cloud_backend_service.dart';
import '../services/feature_flags.dart';
import '../settings/coaching_page.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/canvas_rows.dart' show RowChevron;
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import '../widgets/silk.dart' show HeroSurface, SilkPalette;
import 'guide_pose_picture.dart';
import 'motion_analysis.dart' show motionCoachAvailable;
import 'motion_coach_layout.dart' show MotionScreenScroll;
import 'motion_tutorial_launcher.dart';
import 'motion_exercise_catalog.dart';
import 'motion_exercise_page.dart';
import 'motion_progress_screen.dart';
import 'motion_reference_library.dart';
import 'motion_reference_view.dart';
import 'motion_report_launcher.dart';
import 'motion_routine_catalog.dart';
import 'motion_score.dart' show sessionDayLabel;
import 'motion_session_history.dart';
import 'motion_session_launcher.dart';

/// The front page of Motion Coach.
///
/// It leads with one suggested exercise. Below that are the results so far,
/// one place to choose an exercise or a routine, the analysis of an existing
/// video, and the tutorial.
class MotionCoachHomeScreen extends StatefulWidget {
  const MotionCoachHomeScreen({super.key, this.library, this.history});

  final MotionReferenceLibrary? library;
  final MotionSessionHistory? history;

  @override
  State<MotionCoachHomeScreen> createState() => _MotionCoachHomeScreenState();
}

class _MotionCoachHomeScreenState extends State<MotionCoachHomeScreen> {
  late final MotionReferenceLibrary _library =
      widget.library ?? MotionReferenceLibrary.shared;
  late final MotionSessionHistory _history =
      widget.history ?? MotionSessionHistory.shared;

  /// The list on screen: one for each [MotionExercisePosture], then the
  /// routines.
  int _list = MotionExercisePosture.seated.index;
  bool get _showsRoutines => _list == MotionExercisePosture.values.length;

  /// True while another page covers this one, so the clip does not play
  /// behind it.
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    FeatureFlags.shared.addListener(_refresh);
    unawaited(_loadHistory());
    // The app can stay open for several days, so the switch is read again.
    unawaited(FeatureFlags.shared.refresh(CloudBackendService()));
  }

  @override
  void dispose() {
    FeatureFlags.shared.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => setState(() {});

  Future<void> _loadHistory() async {
    try {
      if (!_history.isLoaded) await _history.load();
      if (mounted) setState(() {});
    } on Object catch (error, stackTrace) {
      AppLogger().warning('Could not load motion history', error, stackTrace);
    }
  }

  /// Runs [open] and reads the history again when the person comes back.
  Future<void> _visit(Future<void> Function() open) async {
    if (_covered) return;
    setState(() => _covered = true);
    try {
      await open();
    } finally {
      if (mounted) {
        setState(() => _covered = false);
        unawaited(_loadHistory());
      }
    }
  }

  Future<void> _push(Widget page) => _visit(
    () => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page)),
  );

  void _openExercise(MotionExerciseDefinition exercise) => unawaited(
    _push(
      MotionExercisePage(
        exercise: exercise,
        library: _library,
        history: _history,
      ),
    ),
  );

  Future<void> _analyzeVideo() async {
    HapticUtils.lightImpact();
    final exercise = await showModalBottomSheet<MotionExerciseDefinition>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 620),
      builder: (_) => const _ExercisePicker(),
    );
    if (exercise == null || !mounted) return;
    await _visit(
      () => pickVideoForReport(
        context,
        exercise,
        library: _library,
        history: _history,
      ),
    );
  }

  /// The exercise to suggest: a seated one the person has not tried yet, and
  /// after that the one they did longest ago. Each has real footage and
  /// measured reference data. Standing exercises are never suggested,
  /// because the app cannot know whether someone is steady on their feet.
  static const List<MotionExerciseDefinition> _suggestions =
      <MotionExerciseDefinition>[
        seatedArmRaiseExercise,
        seatedForwardReachExercise,
        seatedElbowFlexionExercise,
      ];

  MotionExerciseDefinition get _suggested {
    var choice = _suggestions.first;
    DateTime? oldest;
    for (final exercise in _suggestions) {
      final last = _history.lastResultFor(exercise.exerciseId);
      if (last == null) return exercise;
      if (oldest == null || last.completedAt.isBefore(oldest)) {
        oldest = last.completedAt;
        choice = exercise;
      }
    }
    return choice;
  }

  @override
  Widget build(BuildContext context) {
    final available = motionCoachAvailable;
    final hasHistory = _history.entries.isNotEmpty;
    final exercises = [
      for (final exercise in measurableExercises)
        if (exercise.posture.index == _list) exercise,
    ];
    return AppPage(
      title: 'Motion Coach',
      actions: [
        GlassIconButton(
          icon: AppIcons.settings,
          tooltip: 'Motion Coach settings',
          onPressed: () => unawaited(_push(const CoachingPage())),
        ),
      ],
      body: MotionScreenScroll(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Reveal(
              child: _SuggestedExercise(
                exercise: _suggested,
                library: _library,
                playing: !_covered,
                available: available,
                onOpen: () => _openExercise(_suggested),
                onStart: () => unawaited(
                  _visit(
                    () => startMotionExercise(
                      context,
                      _suggested,
                      library: _library,
                      history: _history,
                    ),
                  ),
                ),
              ),
            ),
            if (!available) ...[
              const SizedBox(height: AppSpace.tight),
              Text(
                'Camera sessions and video analysis are currently '
                'unavailable. You can still view each exercise and its '
                'instructions.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
            if (hasHistory) ...[
              const SizedBox(height: AppSpace.tight),
              Reveal(
                delay: const Duration(milliseconds: 90),
                child: _ProgressLine(
                  history: _history,
                  onTap: () =>
                      unawaited(_push(MotionProgressScreen(history: _history))),
                ),
              ),
            ],
            const SizedBox(height: AppSpace.section),
            SectionHeading(
              title: 'Exercises and routines',
              description: _showsRoutines
                  ? 'Several exercises in sequence, with rest periods and no '
                        'recording.'
                  : 'One exercise at a time. It is recorded on your device '
                        'for the report, and the recording is deleted '
                        'afterward.',
            ),
            const SizedBox(height: AppSpace.heading),
            SegmentedTabs(
              labels: const ['Seated', 'Standing', 'Routines'],
              index: _list,
              onChanged: (index) => setState(() => _list = index),
            ),
            const SizedBox(height: AppSpace.tight),
            if (_showsRoutines)
              GroupedSection(
                children: [
                  for (final routine in motionRoutineCatalog)
                    _HomeRow(
                      title: routine.title,
                      facts: routine.facts,
                      onTap: available
                          ? () => unawaited(
                              _visit(
                                () => startMotionRoutine(
                                  context,
                                  routine,
                                  library: _library,
                                  history: _history,
                                ),
                              ),
                            )
                          : null,
                    ),
                ],
              )
            else
              GroupedSection(
                children: [
                  for (final exercise in exercises)
                    _ExerciseRow(
                      exercise: exercise,
                      library: _library,
                      onTap: () => _openExercise(exercise),
                    ),
                ],
              ),
            if (!hasHistory) ...[
              const SizedBox(height: AppSpace.section),
              const _HowItWorks(),
            ],
            const SizedBox(height: AppSpace.section),
            GroupedSection(
              children: [
                _HomeRow(
                  title: 'Analyze a video',
                  facts: const [
                    'Compare a video of yourself with a reference movement',
                  ],
                  onTap: available ? () => unawaited(_analyzeVideo()) : null,
                ),
                // The steps have a button for it before the first session.
                if (hasHistory)
                  _HomeRow(
                    title: 'View the tutorial',
                    facts: const ['Practice with or without the camera'],
                    onTap: () =>
                        unawaited(_visit(() => openMotionTutorial(context))),
                  ),
              ],
            ),
            const SizedBox(height: AppSpace.section),
            Text(
              'Camera frames and videos are processed on your device. '
              'Motion Coach provides feedback for general wellness and '
              'does not replace advice from your care team.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// The exercise to start with: its demonstration, what it takes, and one
/// button.
class _SuggestedExercise extends StatelessWidget {
  const _SuggestedExercise({
    required this.exercise,
    required this.library,
    required this.playing,
    required this.available,
    required this.onOpen,
    required this.onStart,
  });

  final MotionExerciseDefinition exercise;
  final MotionReferenceLibrary library;
  final bool playing;
  final bool available;
  final VoidCallback onOpen;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final quiet = Colors.white.withValues(alpha: 0.86);
    return HeroSurface(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            label: 'View details of ${exercise.shortTitle}',
            child: GestureDetector(
              onTap: onOpen,
              child: SizedBox(
                // Large text needs the room more than the picture does.
                height: usesLargeText(context) ? 150 : 172,
                child: MotionReferenceView(
                  key: ValueKey<String>(exercise.exerciseId),
                  exercise: exercise,
                  library: library,
                  playing: playing,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.card,
              AppSpace.s4,
              AppSpace.card,
              AppSpace.card,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Suggested exercise',
                  style: text.labelMedium?.copyWith(color: quiet),
                ),
                const SizedBox(height: AppSpace.s1),
                Semantics(
                  header: true,
                  child: Text(
                    exercise.shortTitle,
                    style: text.headlineMedium?.copyWith(color: Colors.white),
                  ),
                ),
                const SizedBox(height: AppSpace.s1),
                MetadataLine(
                  exercise.facts,
                  style: text.bodyLarge?.copyWith(color: quiet),
                ),
                const SizedBox(height: AppSpace.s4),
                ModernButton(
                  text: available ? 'Start exercise' : 'View exercise',
                  backgroundColor: Colors.white,
                  textColor: SilkPalette.card.deep,
                  onPressed: available ? onStart : onOpen,
                ),
                const SizedBox(height: AppSpace.s3),
                SourceCredit(motionClipSource, color: quiet),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The three parts of a session, for someone who has not had one yet.
class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  static const _steps = [
    'Position your phone so your body is visible in the camera.',
    'Follow the guide while Motion Coach counts repetitions and gives '
        'feedback.',
    'Review how your movement compared with the reference movement.',
  ];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final number = text.titleMedium?.copyWith(color: context.colors.primary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading(title: 'How it works'),
        const SizedBox(height: AppSpace.heading),
        for (final (index, step) in _steps.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.s3),
            child: MergeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${index + 1}.', style: number),
                  const SizedBox(width: AppSpace.s3),
                  Expanded(child: Text(step, style: text.bodyLarge)),
                ],
              ),
            ),
          ),
        const SizedBox(height: AppSpace.s1),
        ModernButton(
          text: 'View the tutorial',
          isOutlined: true,
          onPressed: () => unawaited(openMotionTutorial(context)),
        ),
      ],
    );
  }
}

/// The number of sessions and the day of the latest one, which open all
/// results.
class _ProgressLine extends StatelessWidget {
  const _ProgressLine({required this.history, required this.onTap});

  final MotionSessionHistory history;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final last = history.entries.first.completedAt;
    final count = history.entries.length;
    return GroupedSection(
      children: [
        _HomeRow(
          title: 'Movement progress',
          facts: [
            // The history drops the oldest session once it is full.
            if (count >= MotionSessionHistory.maximumEntries)
              'Last $count sessions'
            else
              count == 1 ? '1 session' : '$count sessions',
            'Last session: ${sessionDayLabel(context, last)}',
          ],
          onTap: onTap,
        ),
      ],
    );
  }
}

/// One exercise with a picture of its most telling pose.
class _ExerciseRow extends StatelessWidget {
  const _ExerciseRow({
    required this.exercise,
    required this.library,
    required this.onTap,
  });

  final MotionExerciseDefinition exercise;
  final MotionReferenceLibrary library;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _HomeRow(
      title: exercise.shortTitle,
      facts: [exercise.facts.first],
      picture: DecoratedBox(
        decoration: BoxDecoration(
          color: context.colors.surfaceVariant,
          borderRadius: BorderRadius.circular(AppRadius.control),
        ),
        child: SizedBox.square(
          dimension: 72,
          child: GuidePosePicture(exercise: exercise, library: library),
        ),
      ),
      onTap: onTap,
    );
  }
}

/// A row of this page: a name and short facts, with a picture beside them
/// unless large text needs its width.
class _HomeRow extends StatelessWidget {
  const _HomeRow({
    required this.title,
    required this.facts,
    required this.onTap,
    this.picture,
  });

  final String title;
  final List<String> facts;
  final Widget? picture;

  /// Null while Motion Coach is unavailable.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final onTap = this.onTap;
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: onTap != null,
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  HapticUtils.lightImpact();
                  onTap();
                },
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.s4,
              vertical: AppSpace.s3,
            ),
            child: Row(
              children: [
                if (picture case final Widget picture
                    when !usesLargeText(context)) ...[
                  ExcludeSemantics(child: picture),
                  const SizedBox(width: AppSpace.s4),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      MetadataLine(facts),
                    ],
                  ),
                ),
                if (onTap != null && !usesLargeText(context)) ...[
                  const SizedBox(width: AppSpace.s2),
                  const RowChevron(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks which exercise a video shows, so it is compared with the right
/// reference movement.
class _ExercisePicker extends StatelessWidget {
  const _ExercisePicker();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Semantics(
          header: true,
          child: Text(
            'Which exercise is in the video?',
            style: text.headlineSmall,
          ),
        ),
        const SizedBox(height: AppSpace.s6),
        for (final posture in MotionExercisePosture.values) ...[
          GroupedSection(
            header: posture == MotionExercisePosture.seated
                ? 'Seated'
                : 'Standing',
            children: [
              for (final exercise in measurableExercises)
                if (exercise.posture == posture)
                  GroupedRow(
                    title: exercise.shortTitle,
                    onTap: () => Navigator.of(context).pop(exercise),
                  ),
            ],
          ),
          const SizedBox(height: AppSpace.s6),
        ],
      ],
    );
  }
}
