import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:motion_engine/motion_engine.dart';

import '../services/app_logger.dart';
import 'figure/figure_timing.dart';
import 'motion_exercise_catalog.dart';
import 'motion_report_player.dart';
import 'motion_report_track.dart';

/// Milliseconds before a repetition at which a replay starts, so the resting
/// position is seen first.
const int _leadInMs = 300;

/// The part of each demonstration clip that the instructor fills, from 0 to 1.
/// Any other clip is shown whole.
const Map<String, Rect> _clipInstructor = <String, Rect>{
  'seated_bilateral_elbow_flexion': Rect.fromLTRB(0.33, 0.18, 0.68, 1),
  'seated_bilateral_forward_reach': Rect.fromLTRB(0.33, 0.21, 0.61, 0.97),
  'seated_bilateral_lateral_arm_raise': Rect.fromLTRB(0.15, 0.22, 0.87, 1),
  'sit_to_stand': Rect.fromLTRB(0.34, 0.15, 0.66, 0.94),
};

/// The first repetition of each demonstration clip, in milliseconds: when it
/// starts, and when the instructor is back at rest. A new clip needs a new entry.
const Map<String, ({int start, int rest})> _clipRepetition =
    <String, ({int start, int rest})>{
      'seated_bilateral_elbow_flexion': (start: 1870, rest: 6600),
      'seated_bilateral_forward_reach': (start: 1200, rest: 5200),
      'seated_bilateral_lateral_arm_raise': (start: 2000, rest: 7800),
      'sit_to_stand': (start: 2530, rest: 6000),
    };

/// Plays the person's video and the guide together.
///
/// Both start each repetition at the same time. The guide shows one repetition
/// and then rests until the person starts the next one. If it went on by itself,
/// it would lower the arms while the person raises them, and the timing of the
/// person would look wrong.
///
/// Positions are separate listenables, so a moving picture repaints only the
/// joints of the person and the playhead. Nothing here rebuilds a widget at frame rate.
class MotionReportPlayback {
  MotionReportPlayback({
    required TickerProvider vsync,
    required this.exercise,
    required MotionReportPlayer player,
    required this.track,
    required this.repetitions,
    required this.guideRepetition,
  }) : _person = _Clock(player) {
    _ticker = vsync.createTicker((_) => _tick());
    player.addListener(_onPerson);
  }

  final MotionExerciseDefinition exercise;
  final MotionReportTrack track;
  final List<ReportRepetition> repetitions;

  /// How long the guide takes for one repetition.
  final Duration guideRepetition;

  /// Position in the person's video.
  final ValueNotifier<Duration> position = ValueNotifier<Duration>(
    Duration.zero,
  );

  /// Where the figure is, when the guide is not a clip.
  final ValueNotifier<FigureMoment> figure = ValueNotifier<FigureMoment>(
    FigureMoment.start,
  );

  /// Index in [repetitions] of the one on screen. It stays until the next one
  /// begins, so that nothing changes in the pause between them. Null before the
  /// first one.
  final ValueNotifier<int?> current = ValueNotifier<int?>(null);
  final ValueNotifier<bool> playing = ValueNotifier<bool>(false);
  final ValueNotifier<bool> halfSpeed = ValueNotifier<bool>(false);

  /// Set once the guide has loaded.
  final ValueNotifier<MotionReportGuide?> guide =
      ValueNotifier<MotionReportGuide?>(null);

  final _Clock _person;
  _Clock? _guideClock;
  late final Ticker _ticker;

  /// Position in the person's video at which the figure started over, and
  /// whether it began with the left side.
  Duration _figureStart = Duration.zero;
  bool _figureStartsLeft = false;

  /// Whether the clip has shown its repetition.
  bool _guideRests = false;
  int _generation = 0;
  bool _disposed = false;

  MotionReportPlayer get player => _person.player;

  /// Length of the timeline. A player can report a file as a little shorter
  /// than the frames in it, and every repetition has to fit.
  late final Duration duration = <Duration>[
    player.duration,
    track.start + Duration(milliseconds: repetitions.lastOrNull?.endMs ?? 0),
  ].reduce((Duration a, Duration b) => a > b ? a : b);

  /// Load the demonstration clip, or the figure when there is no clip or it
  /// cannot be played.
  Future<void> loadGuide(
    MotionReportPlayer Function(String path, {required bool isAsset}) open,
  ) async {
    if (exercise.demoVideoAsset case final String asset) {
      final MotionReportPlayer clip = open(asset, isAsset: true);
      try {
        await clip.open();
        final Duration start = _guideStart;
        await clip.seek(start);
        if (_disposed) {
          clip.dispose();
          return;
        }
        _guideClock = _Clock(clip);
        guide.value = MotionReportGuide.clip(
          clip,
          _clipInstructor[exercise.exerciseId] ??
              const Rect.fromLTRB(0, 0, 1, 1),
        );
        if (playing.value) unawaited(clip.play());
        return;
      } on Object catch (error, stackTrace) {
        clip.dispose();
        AppLogger().warning('Guide clip failed to load', error, stackTrace);
      }
    }
    if (!_disposed) guide.value = const MotionReportGuide.figure();
  }

  /// Hold the picture at the first repetition, ready to play.
  Future<void> prepare() async {
    final int first = repetitions.firstOrNull?.startMs ?? 0;
    final Duration start = Duration(
      milliseconds: math.max(0, track.start.inMilliseconds + first - _leadInMs),
    );
    _person.jump(start);
    _figureStart = start;
    _figureStartsLeft = repetitions.firstOrNull?.side == 'left';
    _show(start);
    try {
      await player.seek(start);
    } on Object catch (error, stackTrace) {
      AppLogger().warning('Report video could not seek', error, stackTrace);
    }
  }

  Duration get _guideStart => Duration(
    milliseconds: math.max(
      0,
      (_clipRepetition[exercise.exerciseId]?.start ?? 0) - _leadInMs,
    ),
  );

  Future<void> toggle() async {
    if (playing.value) return pause();
    final bool ended =
        player.duration > Duration.zero &&
        position.value >= player.duration - const Duration(milliseconds: 120);
    if (ended) return _playFrom(Duration.zero);
    await _start(++_generation);
  }

  Future<void> pause() async {
    final int generation = ++_generation;
    playing.value = false;
    _person.started = false;
    _ticker.stop();
    await Future.wait(<Future<void>>[
      player.pause(),
      ?_guideClock?.player.pause(),
    ]);
    if (!_disposed && generation == _generation) _show(player.position);
  }

  /// Show repetition [index] from its start, next to the start of the guide.
  Future<void> showRepetition(int index) {
    final int start =
        track.start.inMilliseconds + repetitions[index].startMs - _leadInMs;
    current.value = index;
    return _playFrom(
      Duration(milliseconds: math.max(0, start)),
      startsLeft: repetitions[index].side == 'left',
    );
  }

  /// Step to the repetition before or after the one on screen.
  Future<void> step(int direction) {
    if (repetitions.isEmpty) return Future<void>.value();
    final int? at = current.value;
    final int target;
    if (at != null) {
      target = at + direction;
    } else {
      final int ms = _recordingMs;
      final int next = repetitions.indexWhere((rep) => rep.startMs > ms);
      target = direction > 0
          ? (next < 0 ? repetitions.length - 1 : next)
          : (next < 0 ? repetitions.length - 1 : next - 1);
    }
    return showRepetition(target.clamp(0, repetitions.length - 1));
  }

  Future<void> setHalfSpeed(bool value) async {
    halfSpeed.value = value;
    final double speed = value ? 0.5 : 1;
    _person.speed = speed;
    _guideClock?.speed = speed;
    await Future.wait(<Future<void>>[
      player.setSpeed(speed),
      ?_guideClock?.player.setSpeed(speed),
    ]);
  }

  Future<void> _playFrom(Duration start, {bool startsLeft = false}) async {
    final int generation = ++_generation;
    _person.jump(start);
    position.value = start;
    final _Clock? guideClock = _guideClock;
    guideClock?.jump(_guideStart);
    if (guideClock == null) _startFigure(start, startsLeft: startsLeft);
    try {
      await Future.wait(<Future<void>>[
        player.seek(start),
        ?guideClock?.player.seek(_guideStart),
      ]);
      _guideRests = false;
      await _start(generation);
    } on Object catch (error, stackTrace) {
      AppLogger().warning('Report playback failed', error, stackTrace);
    }
  }

  Future<void> _start(int generation) async {
    if (_disposed || generation != _generation) return;
    playing.value = true;
    if (!_ticker.isActive) unawaited(_ticker.start());
    await Future.wait(<Future<void>>[
      player.play(),
      if (!_guideRests) ?_guideClock?.player.play(),
    ]);
  }

  /// Starts the guide again beside repetition [index] of a video that goes on.
  void _restartGuide(int index) {
    final ReportRepetition rep = repetitions[index];
    final MotionReportPlayer? clip = _guideClock?.player;
    if (clip == null) {
      _startFigure(
        track.start + Duration(milliseconds: rep.startMs - _leadInMs),
        startsLeft: rep.side == 'left',
      );
      return;
    }
    final int generation = _generation;
    unawaited(() async {
      try {
        await clip.seek(_guideStart);
        // Until here, the clip still reports its place at the end.
        _guideRests = false;
        if (_disposed || generation != _generation) return;
        await clip.play();
      } on Object catch (error, stackTrace) {
        AppLogger().warning('Guide could not start over', error, stackTrace);
      }
    }());
  }

  void _startFigure(Duration start, {required bool startsLeft}) {
    _figureStart = start;
    _figureStartsLeft = startsLeft;
    _moveFigure();
  }

  void _restClip() {
    final MotionReportPlayer? clip = _guideClock?.player;
    final int? rest = _clipRepetition[exercise.exerciseId]?.rest;
    if (clip == null || rest == null || _guideRests) return;
    if (clip.position.inMilliseconds < rest) return;
    _guideRests = true;
    unawaited(clip.pause());
  }

  /// Follow a stop that the report did not ask for, such as the end of the
  /// video or the app leaving the screen.
  void _onPerson() {
    if (_disposed) return;
    _person.sync();
    if (player.isPlaying) {
      _person.started = true;
    } else if (playing.value && _person.started) {
      unawaited(pause());
    }
  }

  void _tick() {
    if (_disposed) return;
    final int? before = current.value;
    _show(_person.now);
    if (current.value case final int now when now != before) {
      _restartGuide(now);
    }
    _guideClock == null ? _moveFigure() : _restClip();
  }

  /// Moves the figure at the pace of the guide, so that it leaves the resting
  /// position together with the person.
  void _moveFigure() {
    final double pace =
        FigureMoment.repetition.inMicroseconds / guideRepetition.inMicroseconds;
    final Duration since =
        position.value - _figureStart - const Duration(milliseconds: _leadInMs);
    // The figure rests for its first second, and stops at the end of one
    // repetition.
    final Duration at = const Duration(seconds: 1) + since * pace;
    final Duration last =
        FigureMoment.repetition - const Duration(microseconds: 1);
    figure.value = FigureMoment.at(
      (at.isNegative
              ? Duration.zero
              : at > last
              ? last
              : at) +
          (_figureStartsLeft ? FigureMoment.repetition : Duration.zero),
      alternates: exercise.goingOutOther != exercise.goingOut,
    );
  }

  int get _recordingMs => (position.value - track.start).inMilliseconds;

  void _show(Duration at) {
    position.value = at;
    final int ms = _recordingMs;
    final int index = repetitions.lastIndexWhere(
      (rep) => ms >= rep.startMs - _leadInMs,
    );
    current.value = index < 0 ? null : index;
  }

  /// Releases the guide. The caller owns the person's player.
  void dispose() {
    _disposed = true;
    _ticker.dispose();
    player.removeListener(_onPerson);
    _guideClock?.player.dispose();
    position.dispose();
    figure.dispose();
    current.dispose();
    playing.dispose();
    halfSpeed.dispose();
    guide.dispose();
  }
}

/// What the guide panel shows: a clip of an instructor, or the figure.
class MotionReportGuide {
  const MotionReportGuide.clip(MotionReportPlayer this.clip, this.instructor);
  const MotionReportGuide.figure() : clip = null, instructor = Rect.zero;

  /// Null for the figure.
  final MotionReportPlayer? clip;

  /// The part of [clip] to show large, from 0 to 1.
  final Rect instructor;
}

/// A smooth position for a player that reports a few times a second.
class _Clock {
  _Clock(this.player);

  final MotionReportPlayer player;
  final Stopwatch _since = Stopwatch();
  Duration _reported = Duration.zero;
  double _speed = 1;

  /// Whether the platform confirmed that playback began.
  bool started = false;

  /// A stalled player must not let the joints run ahead of the picture.
  static const int _maximumAheadMs = 600;

  set speed(double value) {
    jump(now);
    _speed = value;
  }

  void jump(Duration position) {
    _reported = position;
    _since.reset();
  }

  void sync() {
    if (!player.isPlaying) {
      _since
        ..stop()
        ..reset();
    } else if (!_since.isRunning || player.position != _lastSeen) {
      _reported = player.position;
      _since
        ..reset()
        ..start();
    }
    _lastSeen = player.position;
  }

  Duration _lastSeen = Duration.zero;

  Duration get now =>
      _reported +
      Duration(
        milliseconds:
            (math.min(_since.elapsedMilliseconds, _maximumAheadMs) * _speed)
                .round(),
      );
}
