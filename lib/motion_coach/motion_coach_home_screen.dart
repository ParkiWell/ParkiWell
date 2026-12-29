import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/app_logger.dart';
import '../services/cloud_backend_service.dart';
import '../services/feature_flags.dart';
import '../settings/coaching_page.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import 'guide_pose_picture.dart';
import 'motion_analysis.dart' show motionCoachAvailable;
import 'motion_coach_layout.dart' show motionContentMaxWidth;
import 'motion_coach_practice.dart';
import 'motion_exercise_catalog.dart';
import 'motion_exercise_page.dart';
import 'motion_progress_screen.dart';
import 'motion_reference_library.dart';
import 'motion_reference_view.dart';
import 'motion_report_launcher.dart';
import 'motion_routine_catalog.dart';
import 'motion_session_history.dart';
import 'motion_session_launcher.dart';

/// The front page of the motion coach.
///
/// It answers one question first: what to do now. Below that are every
/// exercise as a picture, the longer routines, and a way to check a video.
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
  MotionExercisePosture _posture = MotionExercisePosture.seated;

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
      await _history.load();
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

  Future<void> _checkVideo() async {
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

  /// The exercise to do now: a seated one the person has not tried yet, and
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
        if (exercise.posture == _posture) exercise,
    ];
    return AppPage(
      title: 'Motion coach',
      actions: [
        GlassIconButton(
          icon: AppIcons.settings,
          tooltip: 'Coaching settings',
          onPressed: () => unawaited(_push(const CoachingPage())),
        ),
      ],
      body: CustomScrollView(
        slivers: [
          _section(
            top: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Reveal(
                  child: _NowCard(
                    exercise: _suggested,
                    library: _library,
                    isFirst: !hasHistory,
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
                const SizedBox(height: 28),
                Reveal(
                  delay: const Duration(milliseconds: 90),
                  child: hasHistory
                      ? _ProgressLine(
                          history: _history,
                          onTap: () => unawaited(
                            _push(MotionProgressScreen(history: _history)),
                          ),
                        )
                      : const _HowItWorks(),
                ),
                const SizedBox(height: AppSpace.section),
                const SectionHeading(title: 'Exercises'),
                const SizedBox(height: 14),
                SegmentedTabs(
                  labels: const ['Seated', 'Standing'],
                  index: _posture.index,
                  onChanged: (index) => setState(
                    () => _posture = MotionExercisePosture.values[index],
                  ),
                ),
                const SizedBox(height: 18),
              ],
            ),
          ),
          _section(
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) {
                final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
                final width = constraints.crossAxisExtent;
                final columns = scale > 1.6 ? 1 : (width / 200).floor() + 1;
                final count = columns.clamp(1, 4);
                final tile = (width - 14 * (count - 1)) / count;
                return SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: count,
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 14,
                    mainAxisExtent:
                        (tile * 0.80).clamp(120, 190) +
                        (hasHistory ? 74 : 54) * scale,
                  ),
                  itemCount: exercises.length,
                  itemBuilder: (context, index) => _ExerciseTile(
                    exercise: exercises[index],
                    library: _library,
                    lastScore: _history
                        .lastResultFor(exercises[index].exerciseId)
                        ?.score,
                    onTap: () => _openExercise(exercises[index]),
                  ),
                );
              },
            ),
          ),
          _section(
            bottom: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: AppSpace.section),
                const SectionHeading(title: 'Longer routines'),
                const SizedBox(height: 14),
                GroupedSection(
                  children: [
                    for (final routine in motionRoutineCatalog)
                      GroupedRow(
                        title: routine.title,
                        subtitle: routine.requiresStanding
                            ? '${routine.approximateMinutes} minutes, with standing'
                            : '${routine.approximateMinutes} minutes, seated',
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
                ),
                const SizedBox(height: AppSpace.section),
                const SectionHeading(title: 'Already have a video?'),
                const SizedBox(height: 8),
                Text(
                  'Choose a video of yourself doing an exercise. The coach '
                  'compares it with the guide and writes a full report.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 16),
                ModernButton(
                  text: 'Check a video',
                  icon: AppIcons.video,
                  isOutlined: true,
                  onPressed: () => unawaited(_checkVideo()),
                ),
                const SizedBox(height: 28),
                Text(
                  'Videos and body tracking stay on this phone. Feedback is '
                  'for general wellness and does not replace your care team.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// One block of the page, held to the readable width and the page margins.
  Widget _section({
    Widget? child,
    Widget? sliver,
    bool top = false,
    bool bottom = false,
  }) {
    final padding = pagePadding(context);
    final extra =
        ((MediaQuery.sizeOf(context).width - motionContentMaxWidth) / 2).clamp(
          padding.left,
          double.infinity,
        );
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
        extra,
        // The first card has its own edge, so it sits closer to the title.
        top ? math.max(padding.top - 14, 0) : 0,
        extra,
        bottom ? padding.bottom : 0,
      ),
      sliver: sliver ?? SliverToBoxAdapter(child: child),
    );
  }
}

/// What to do now: the exercise playing at full width, with one button.
class _NowCard extends StatelessWidget {
  const _NowCard({
    required this.exercise,
    required this.library,
    required this.isFirst,
    required this.playing,
    required this.available,
    required this.onOpen,
    required this.onStart,
  });

  final MotionExerciseDefinition exercise;
  final MotionReferenceLibrary library;
  final bool isFirst;
  final bool playing;
  final bool available;
  final VoidCallback onOpen;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(AppRadius.hero);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        color: const Color(0xFF0D2A6B),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0D2A6B).withValues(alpha: 0.30),
            blurRadius: 34,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              button: true,
              label: 'About ${exercise.shortTitle}',
              child: GestureDetector(
                onTap: onOpen,
                child: SizedBox(
                  height: 250,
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
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    exercise.shortTitle,
                    // A word of the title has to fit the card in one piece.
                    textScaler: MediaQuery.textScalerOf(
                      context,
                    ).clamp(maxScaleFactor: 1.6),
                    style: text.headlineMedium?.copyWith(color: Colors.white),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isFirst
                        ? 'A good first one: sitting down, about two minutes.'
                        : '${exercise.minimumRecordingRepetitions} to '
                              '${exercise.maximumRecordingRepetitions} '
                              'movements, sitting down.',
                    style: text.bodyLarge?.copyWith(
                      color: Colors.white.withValues(alpha: 0.86),
                    ),
                  ),
                  const SizedBox(height: 20),
                  ModernButton(
                    text: available ? 'Start' : 'See how it is done',
                    backgroundColor: Colors.white,
                    textColor: const Color(0xFF12388F),
                    onPressed: available ? onStart : onOpen,
                  ),
                  const SizedBox(height: 14),
                  Center(
                    child: Text(
                      motionClipCredit,
                      style: text.labelSmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The three steps of a session, for someone who has not had one yet.
class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  static const _steps = [
    'Stand your phone up and step back until it sees you',
    'Move along with the guide while it counts and talks to you',
    'Read what went well and what to change next time',
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        for (var i = 0; i < _steps.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 40,
                  child: Text(
                    '${i + 1}',
                    style: text.headlineMedium?.copyWith(
                      color: colors.primary,
                      height: 1,
                    ),
                  ),
                ),
                Expanded(child: Text(_steps[i], style: text.bodyLarge)),
              ],
            ),
          ),
        const SizedBox(height: 22),
        ModernButton(
          text: 'Try it without the camera',
          isOutlined: true,
          onPressed: () => unawaited(openMotionPractice(context)),
        ),
      ],
    );
  }
}

/// The latest result in one line, which opens all of them.
class _ProgressLine extends StatelessWidget {
  const _ProgressLine({required this.history, required this.onTap});

  final MotionSessionHistory history;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final latest = history.entries.first;
    final score = latest.overallScore;
    final count = history.entries.length;
    return GroupedSection(
      children: [
        GroupedRow(
          title: 'Your progress',
          subtitle: count == 1 ? '1 session so far' : '$count sessions so far',
          value: score == null ? null : 'Last score ${score.round()}',
          onTap: onTap,
        ),
      ],
    );
  }
}

/// One exercise as a picture of its most telling pose.
class _ExerciseTile extends StatelessWidget {
  const _ExerciseTile({
    required this.exercise,
    required this.library,
    required this.lastScore,
    required this.onTap,
  });

  final MotionExerciseDefinition exercise;
  final MotionReferenceLibrary library;
  final double? lastScore;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    final score = lastScore;
    return Semantics(
      button: true,
      label: score == null
          ? exercise.shortTitle
          : '${exercise.shortTitle}, last score ${score.round()}',
      child: ExcludeSemantics(
        child: Material(
          color: colors.surface,
          borderRadius: BorderRadius.circular(AppRadius.card),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              HapticUtils.lightImpact();
              onTap();
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ColoredBox(
                    color: colors.primary.withValues(
                      alpha: context.isDarkMode ? 0.16 : 0.09,
                    ),
                    child: GuidePosePicture(
                      exercise: exercise,
                      library: library,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        exercise.shortTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleMedium,
                      ),
                      if (score != null)
                        Text(
                          'Last score ${score.round()}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks which exercise a chosen video shows, so it is compared with the
/// right guide.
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
        const SizedBox(height: 18),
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
          const SizedBox(height: 22),
        ],
      ],
    );
  }
}
