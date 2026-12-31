import 'dart:async';

import 'package:flutter/material.dart';

import '../services/app_logger.dart';
import '../services/cloud_backend_service.dart';
import '../services/feature_flags.dart';
import '../services/practice_suggestion.dart' show suggestExercise;
import '../settings/coaching_page.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_modal.dart';
import '../widgets/app_page.dart';
import '../widgets/canvas_rows.dart' show RowChevron;
import '../widgets/choice_pill.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import '../widgets/sheet_frame.dart';
import '../widgets/settle_touches.dart';
import '../widgets/silk.dart' show HeroSurface, SilkPalette;
import 'figure/motion_figure.dart';
import 'motion_analysis.dart' show motionCoachAvailable;
import 'motion_coach_layout.dart' show MotionScreenScroll;
import 'motion_coach_preferences.dart';
import 'motion_coach_preview.dart';
import 'motion_tutorial_launcher.dart';
import 'motion_exercise_catalog.dart';
import 'motion_exercise_page.dart';
import 'motion_progress_screen.dart';
import 'motion_reference_library.dart';
import 'motion_report_launcher.dart';
import 'motion_routine_catalog.dart';
import 'motion_session_history.dart';
import 'motion_session_launcher.dart';
import 'motion_exercise_facts.dart';

/// The front page of Motion Coach.
///
/// A first visit begins with what Motion Coach does and one exercise to begin
/// with. After that the page leads with the suggested exercise. Below are the
/// results so far, the exercises by position and body area or the routines, and
/// the analysis of an existing video.
class MotionCoachHomeScreen extends StatefulWidget {
  const MotionCoachHomeScreen({
    super.key,
    this.library,
    this.history,
    this.preferences,
    this.showsRoutines = false,
  });

  final MotionReferenceLibrary? library;
  final MotionSessionHistory? history;
  final MotionCoachPreferences? preferences;

  /// Whether the page opens on the routines and not on the exercises.
  final bool showsRoutines;

  @override
  State<MotionCoachHomeScreen> createState() => _MotionCoachHomeScreenState();
}

class _MotionCoachHomeScreenState extends State<MotionCoachHomeScreen> {
  late final MotionReferenceLibrary _library =
      widget.library ?? MotionReferenceLibrary.shared;
  late final MotionSessionHistory _history =
      widget.history ?? MotionSessionHistory.shared;
  late final MotionCoachPreferences _preferences =
      widget.preferences ?? MotionCoachPreferences.shared;

  /// False until the page knows whether this is a first visit.
  bool _isReady = false;

  late bool _showsRoutines = widget.showsRoutines;

  /// Seated comes first, because the app cannot know whether someone is steady
  /// on their feet.
  MotionExercisePosture _posture = MotionExercisePosture.seated;

  /// True while another page opens or covers this one, so a second tap does not
  /// open it again.
  bool _covered = false;

  int _recordsVersion = Singleton().healthDataVersion;
  MotionExerciseDefinition _suggested = _readSuggested();

  @override
  void initState() {
    super.initState();
    FeatureFlags.shared.addListener(_refresh);
    _history.addListener(_refresh);
    _preferences.addListener(_refresh);
    Singleton().addListener(_onRecords);
    unawaited(_load());
    // The app can stay open for several days, so the switch is read again.
    unawaited(FeatureFlags.shared.refresh(CloudBackendService()));
  }

  @override
  void dispose() {
    FeatureFlags.shared.removeListener(_refresh);
    _history.removeListener(_refresh);
    _preferences.removeListener(_refresh);
    Singleton().removeListener(_onRecords);
    super.dispose();
  }

  void _refresh() => setState(() {});

  /// The suggested exercise follows the practice records. The singleton also
  /// notifies for other reasons.
  void _onRecords() {
    final version = Singleton().healthDataVersion;
    if (version == _recordsVersion) return;
    setState(() {
      _recordsVersion = version;
      _suggested = _readSuggested();
    });
  }

  static MotionExerciseDefinition _readSuggested() =>
      suggestExercise(Singleton().recoverySessions).exercise;

  Future<void> _load() async {
    try {
      if (!_history.isLoaded) await _history.load();
      if (!_preferences.isLoaded) await _preferences.load();
    } on Object catch (error, stackTrace) {
      AppLogger().warning('Could not load motion history', error, stackTrace);
    }
    if (mounted) setState(() => _isReady = true);
  }

  Future<void> _openTutorial() async {
    await _visit(() => openMotionTutorial(context, library: _library));
    await _preferences.setIntroduced();
  }

  Future<void> _visit(Future<void> Function() open) async {
    if (_covered) return;
    setState(() => _covered = true);
    try {
      await open();
    } finally {
      if (mounted) setState(() => _covered = false);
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
    final exercise = await showAppSheet<MotionExerciseDefinition>(
      context: context,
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

  List<MotionExerciseDefinition> _exercisesFor(MotionBodyArea area) => [
    for (final exercise in motionExerciseCatalog)
      if (exercise.posture == _posture && exercise.bodyArea == area) exercise,
  ];

  @override
  Widget build(BuildContext context) {
    final available = motionCoachAvailable;
    final hasHistory = _history.entries.isNotEmpty;
    final isFirstVisit = available && !hasHistory && !_preferences.isIntroduced;
    return AppPage(
      title: 'Motion Coach',
      actions: [
        GlassIconButton(
          icon: AppIcons.help,
          tooltip: 'Learn how it works',
          onPressed: () => unawaited(_openTutorial()),
        ),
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
            if (isFirstVisit) ...[
              // The page stays empty here for the moment of loading, so nobody
              // sees one start turn into the other.
              if (_isReady)
                Reveal(
                  child: _Introduction(
                    onShow: () => unawaited(_openTutorial()),
                    onClose: () => unawaited(_preferences.setIntroduced()),
                  ),
                ),
              const SizedBox(height: AppSpace.section),
              GroupedSection(
                header: 'Suggested exercise',
                children: [
                  _ExerciseRow(
                    exercise: _suggested,
                    onTap: () => _openExercise(_suggested),
                  ),
                ],
              ),
            ] else
              Reveal(
                child: _SuggestedExercise(
                  exercise: _suggested,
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
                "Camera sessions and video analysis aren't available right "
                'now. You can still open any exercise and follow its '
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
            SegmentedTabs(
              labels: const ['Exercises', 'Routines'],
              index: _showsRoutines ? 1 : 0,
              onChanged: (index) => setState(() => _showsRoutines = index == 1),
            ),
            const SizedBox(height: AppSpace.tight),
            // The two lists have different rows in one place.
            SettleTouches(
              trigger: _showsRoutines,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_showsRoutines)
                    GroupedSection(
                      children: [
                        for (final routine in motionRoutineCatalog)
                          _HomeRow(
                            title: routine.title,
                            facts: routineFacts(routine),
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
                  else ...[
                    Wrap(
                      spacing: AppSpace.s2,
                      runSpacing: AppSpace.s2,
                      children: [
                        for (final posture in MotionExercisePosture.values)
                          ChoicePill(
                            label: _postureName(posture),
                            selected: posture == _posture,
                            onTap: () => setState(() => _posture = posture),
                          ),
                      ],
                    ),
                    for (final area in MotionBodyArea.values)
                      if (_exercisesFor(area) case final exercises
                          when exercises.isNotEmpty) ...[
                        const SizedBox(height: AppSpace.s6),
                        GroupedSection(
                          header: area.label,
                          children: [
                            for (final exercise in exercises)
                              _ExerciseRow(
                                exercise: exercise,
                                onTap: () => _openExercise(exercise),
                              ),
                          ],
                        ),
                      ],
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpace.tight),
            Text(
              _showsRoutines
                  ? 'A routine has several exercises with rest breaks in '
                        'between. Motion Coach follows your movements but '
                        "doesn't record a video."
                  : 'With the camera, Motion Coach records a video on your '
                        'device for your report and deletes it when you close '
                        'the report.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpace.section),
            GroupedSection(
              children: [
                _HomeRow(
                  title: 'Analyze a video',
                  facts: const [
                    (
                      null,
                      'Compare a video of yourself with the demonstration',
                    ),
                  ],
                  onTap: available ? () => unawaited(_analyzeVideo()) : null,
                ),
              ],
            ),
            const SizedBox(height: AppSpace.section),
            Text(
              'Motion Coach processes camera images and videos on your device. '
              "Its feedback is for general wellness and doesn't replace advice "
              'from your care team.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

String _postureName(MotionExercisePosture posture) =>
    posture == MotionExercisePosture.seated ? 'Seated' : 'Standing';

/// The exercise to start with: its picture, what it takes, and the ways to
/// start it or to read about it first.
class _SuggestedExercise extends StatelessWidget {
  const _SuggestedExercise({
    required this.exercise,
    required this.available,
    required this.onOpen,
    required this.onStart,
  });

  final MotionExerciseDefinition exercise;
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
          // The button below opens the same page.
          ExcludeSemantics(
            child: GestureDetector(
              onTap: onOpen,
              child: SizedBox(
                // Large text needs the room more than the picture does.
                height: usesLargeText(context) ? 150 : 200,
                child: MotionFigure.still(exercise: exercise),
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
                FactsLine(
                  exerciseFacts(exercise),
                  style: text.bodyLarge?.copyWith(color: quiet),
                  color: quiet,
                ),
                const SizedBox(height: AppSpace.s4),
                ModernButton(
                  text: available ? 'Start with the camera' : 'View exercise',
                  prefersOneLine: true,
                  backgroundColor: Colors.white,
                  textColor: SilkPalette.card.deep,
                  onPressed: available ? onStart : onOpen,
                ),
                if (available)
                  TextActionButton(
                    text: 'View exercise',
                    color: Colors.white,
                    onPressed: onOpen,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// What Motion Coach does, for someone who has not used it yet. It goes away
/// for good with either answer.
class _Introduction extends StatelessWidget {
  const _Introduction({required this.onShow, required this.onClose});

  final VoidCallback onShow;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Large text needs the room more than the picture does. On a small
        // phone the button stays in the first view.
        if (!usesLargeText(context)) ...[
          MotionCoachPreview(
            height: (MediaQuery.sizeOf(context).height * 0.3).clamp(170, 250),
          ),
          const SizedBox(height: AppSpace.s6),
        ],
        Semantics(
          header: true,
          child: WholeWordText(
            'Exercise with Motion Coach',
            style: text.headlineMedium,
          ),
        ),
        const SizedBox(height: AppSpace.s2),
        WholeWordText(
          "Motion Coach uses your phone's camera to count repetitions and give "
          'you feedback as you exercise.',
          style: text.bodyLarge,
        ),
        const SizedBox(height: AppSpace.s4),
        ModernButton(text: 'See how it works', onPressed: onShow),
        TextActionButton(text: 'Skip to exercises', onPressed: onClose),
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
    final last = history.lastSessionAt;
    final count = history.entries.length;
    return GroupedSection(
      children: [
        _HomeRow(
          title: 'Motion Coach results',
          facts: [
            // The history drops the oldest session once it is full.
            if (count >= MotionSessionHistory.maximumEntries)
              (null, 'Last $count sessions')
            else
              (null, counted(count, 'session')),
            if (last != null)
              (
                null,
                'Last session: '
                    '${shortDayLabel(last.toLocal(), DateTime.now())}',
              ),
          ],
          onTap: onTap,
        ),
      ],
    );
  }
}

/// One exercise with a picture of its most telling pose.
class _ExerciseRow extends StatelessWidget {
  const _ExerciseRow({required this.exercise, required this.onTap});

  final MotionExerciseDefinition exercise;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _HomeRow(
      title: exercise.shortTitle,
      facts: exerciseFacts(exercise, showsPosture: false),
      note: exercise.cameraFeedback.label,
      picture: DecoratedBox(
        decoration: BoxDecoration(
          color: context.colors.surfaceVariant,
          borderRadius: BorderRadius.circular(AppRadius.control),
        ),
        child: SizedBox.square(
          dimension: 72,
          child: MotionFigure.still(exercise: exercise, onStage: false),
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
    this.note,
  });

  final String title;
  final List<Fact> facts;

  /// A quiet line under the facts.
  final String? note;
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
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                          // The facts below have the whole width.
                          if (onTap != null && usesLargeText(context))
                            const RowChevron(),
                        ],
                      ),
                      const SizedBox(height: 2),
                      FactsLine(facts),
                      if (note case final String note)
                        Text(
                          note,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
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

/// Asks which exercise a video shows, so it is compared with the right guide.
class _ExercisePicker extends StatelessWidget {
  const _ExercisePicker();

  @override
  Widget build(BuildContext context) {
    return SheetFrame.long(
      title: 'Which exercise is in the video?',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final posture in MotionExercisePosture.values) ...[
            GroupedSection(
              header: _postureName(posture),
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
      ),
    );
  }
}
