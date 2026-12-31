import 'dart:math' as math;

import 'package:motion_engine/motion_engine.dart';

import 'figure/motion_figure.dart' show FigurePhase;
import 'motion_exercise_catalog.dart';
import 'motion_session_words.dart';

/// The one instruction of a live exercise, and the figure beside it.
///
/// Both follow what the person is doing now, so they never disagree with each
/// other or with the movement. A suggestion is about the next movement, so it is
/// shown while the person rests and ends when that movement begins.
class MotionLiveCue {
  MotionLiveCue(this.exercise);

  final MotionExerciseDefinition exercise;

  /// A headline stays this long, in milliseconds, so it can be read.
  static const int _readMs = 800;

  /// How long a suggestion is shown, in milliseconds, while it applies.
  static const int suggestionMs = 5000;

  /// Below this length of a repetition, in seconds, two headlines in turn come
  /// too fast to read. They return above [_slowS].
  static const double _fastS = 3;
  static const double _slowS = 3.5;

  FigurePhase _half = FigurePhase.goingOut;
  int? _since;
  int? _last;
  bool _isFast = false;
  String? _side;
  String? _suggestion;
  FigurePhase _suggestedFor = FigurePhase.goingOut;
  bool _isPraise = false;
  int _shownMs = 0;
  final Set<ExerciseCueKind> _given = <ExerciseCueKind>{};

  /// The half of the movement that the words are about.
  FigurePhase get half => _isFast ? FigurePhase.goingOut : _half;

  /// Whether the figure shows the left side at work.
  bool get isOtherSide => _side == 'right';

  /// Whether [text] is a suggestion or praise in place of the instruction.
  bool get isSuggestion => _suggestion != null && _half == _suggestedFor;
  bool get isPraise => isSuggestion && _isPraise;

  String get text {
    if (isSuggestion) return _suggestion!;
    if (_isFast) return bothWays(exercise);
    return instructionFor(_half);
  }

  /// The words for [half] with the side that comes next.
  String instructionFor(FigurePhase half) => half == FigurePhase.comingBack
      ? exercise.comingBack
      : _side == 'left' || _side == 'right'
      ? exercise.goingOutOther
      : exercise.goingOut;

  /// Follows [motion] at [nowMs]. A phase that nobody can see changes nothing.
  void follow(LiveMotionState motion, int nowMs) {
    final int passed = math.max(0, nowMs - (_last ?? nowMs));
    _last = nowMs;
    if (isSuggestion) {
      _shownMs += passed;
      final bool hasBegun =
          _suggestedFor == FigurePhase.goingOut &&
          motion.phase == LiveExercisePhase.goingOut;
      if (_shownMs >= (hasBegun ? _readMs : suggestionMs)) _suggestion = null;
    }
    final FigurePhase? half = switch (motion.phase) {
      LiveExercisePhase.rest ||
      LiveExercisePhase.goingOut => FigurePhase.goingOut,
      LiveExercisePhase.atTop ||
      LiveExercisePhase.comingBack => FigurePhase.comingBack,
      LiveExercisePhase.unknown => null,
    };
    if (half == null || half == _half) return;
    if (_since != null && nowMs - _since! < _readMs) return;
    _half = half;
    _since = nowMs;
  }

  /// Takes note of a counted repetition of [seconds] that [side] did.
  void count({required double seconds, String? side}) {
    _side = side;
    _isFast = seconds < (_isFast ? _slowS : _fastS);
    // It was about the repetition that has just ended.
    _suggestion = null;
  }

  /// Takes a prompt of the coach. Returns what to say, one sentence after the
  /// other, which is empty for a prompt that has nothing new to tell.
  List<String> take(LiveExerciseCue cue) {
    final ExerciseCueKind kind = cue.kind;
    if (kind == ExerciseCueKind.positive) {
      final String? praise = praiseFor(cue.praise);
      if (praise == null) return const <String>[];
      _show(praise, isPraise: true);
      return <String>[praise];
    }
    final String prompt = promptFor(kind, exercise);
    // The headline already says how to begin.
    if (kind == ExerciseCueKind.readyToStart) return <String>[prompt];
    final bool explains =
        kind == ExerciseCueKind.returnToStart ||
        kind == ExerciseCueKind.tooSmall ||
        kind == ExerciseCueKind.differentMovement;
    // Advice that did not help once does not help the second time. What
    // explains a missing number has to be said each time.
    if (!explains && !_given.add(kind)) return const <String>[];
    _show(
      prompt,
      half: kind == ExerciseCueKind.returnToStart
          ? FigurePhase.comingBack
          : FigurePhase.goingOut,
    );
    return <String>[
      if (kind == ExerciseCueKind.tooSmall) SessionLines.tooSmall,
      prompt,
    ];
  }

  void _show(
    String text, {
    FigurePhase half = FigurePhase.goingOut,
    bool isPraise = false,
  }) {
    _suggestion = text;
    _suggestedFor = half;
    _isPraise = isPraise;
    _shownMs = 0;
  }

  /// Leaves the suggestion and starts over, for a pause or a person who left.
  void interrupt() {
    _suggestion = null;
    _half = FigurePhase.goingOut;
    _since = _last = null;
  }
}
