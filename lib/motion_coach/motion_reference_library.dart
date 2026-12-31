import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:motion_engine/motion_engine.dart';

import 'motion_exercise_catalog.dart';

/// Asset-backed source of the engine's reference documents.
///
/// `packages/motion_engine` deliberately has no Flutter, file, or network
/// dependency, so it consumes `exercise-template.v1` and `routine.v1`
/// documents that somebody else loads. This class is that adapter: it reads
/// the vendored assets once, caches them, and then hands the engine a purely
/// synchronous lookup, which is what [RoutineSession] requires.
///
/// Templates are generated artifacts of the motion-coach-cv engine repo;
/// regenerate them with `scripts/sync-motion-assets.py` rather than editing the
/// JSON by hand.
class MotionReferenceLibrary {
  MotionReferenceLibrary({AssetBundle? bundle}) : _bundle = bundle;

  /// Process-wide instance so a template is decoded at most once per launch.
  /// Tests construct their own instances, reading the real bundled assets.
  static final MotionReferenceLibrary shared = MotionReferenceLibrary();

  static const String templateAssetPrefix = 'assets/motion/templates/';
  static const String routineAssetPrefix = 'assets/motion/routines/';

  final AssetBundle? _bundle;
  final Map<String, Map<String, Object?>> _templates =
      <String, Map<String, Object?>>{};
  final Map<String, RoutineDefinition> _routines =
      <String, RoutineDefinition>{};

  AssetBundle get _assets => _bundle ?? rootBundle;

  bool get isLoaded => _templates.isNotEmpty;

  /// Load every template referenced by the catalog. Routines stay lazy because
  /// a session only ever needs one.
  Future<void> loadTemplates() async {
    if (_templates.length == motionExerciseCatalog.length) return;
    for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
      await templateFor(exercise.exerciseId);
    }
  }

  Future<Map<String, Object?>> templateFor(String exerciseId) async {
    final Map<String, Object?>? cached = _templates[exerciseId];
    if (cached != null) return cached;
    final Map<String, Object?> document = await _decode(
      '$templateAssetPrefix$exerciseId.template.v1.json',
    );
    if (document['schema_version'] != 'exercise-template.v1') {
      throw FormatException('unsupported template schema for $exerciseId');
    }
    if (document['exercise_id'] != exerciseId) {
      throw FormatException('template $exerciseId declares a different id');
    }
    return _templates[exerciseId] = _onDeviceScale(document);
  }

  /// Main angle at rest and range of the movement in each reference video, in
  /// degrees, as measured by the pose model that this app runs.
  ///
  /// The templates were measured with a larger model, which reads the same
  /// movement up to 18 percent smaller or larger. A person who copies the
  /// video exactly has to reach 100 percent of the guide, so both sides need
  /// the same measure. `integration_test/motion_reference_scale_test.dart`
  /// checks the ranges on a device.
  static const Map<String, ({double rest, double range})> _measuredDegrees =
      <String, ({double rest, double range})>{
        'seated_bilateral_lateral_arm_raise': (rest: 16.9, range: 89.1),
        'seated_bilateral_forward_reach': (rest: 23.4, range: 64.5),
        'seated_bilateral_elbow_flexion': (rest: 23.4, range: 78.9),
        'sit_to_stand': (rest: 100.2, range: 61.4),
        'standing_hip_flexion': (rest: 15.5, range: 89.2),
      };

  static Map<String, Object?> _onDeviceScale(Map<String, Object?> document) {
    final ({double rest, double range})? measured =
        _measuredDegrees[document['exercise_id']];
    if (measured == null) return document;
    final Map<String, Object?> rep = document['rep']! as Map<String, Object?>;
    final Map<String, Object?> ranges = rep['rom_deg']! as Map<String, Object?>;
    final String signal = document['primary_signal']! as String;
    final Map<String, Object?> range = ranges[signal]! as Map<String, Object?>;
    final double scale = measured.range / (range['median']! as num);
    final Map<String, Object?> reference =
        document['reference_series']! as Map<String, Object?>;
    final Map<String, Object?> series =
        reference['features']! as Map<String, Object?>;
    final List<num> angles = (series[signal]! as List<Object?>).cast<num>();
    final num low = angles.reduce(math.min);
    final double stretch = measured.range / (angles.reduce(math.max) - low);
    return <String, Object?>{
      ...document,
      'rep': <String, Object?>{
        ...rep,
        'rom_deg': <String, Object?>{
          ...ranges,
          signal: range.map(
            (String name, Object? value) =>
                MapEntry<String, Object?>(name, (value! as num) * scale),
          ),
        },
      },
      'reference_series': <String, Object?>{
        ...reference,
        'features': <String, Object?>{
          ...series,
          signal: <double>[
            for (final num angle in angles)
              measured.rest + (angle - low) * stretch,
          ],
        },
      },
    };
  }

  /// Synchronous accessor for already-loaded templates.
  ///
  /// [RoutineSession] builds every step's coach in its constructor and cannot
  /// await, so callers must [loadTemplates] (or [loadRoutine]) first.
  Map<String, Object?> template(String exerciseId) {
    final Map<String, Object?>? document = _templates[exerciseId];
    if (document == null) {
      throw StateError('template $exerciseId was not loaded');
    }
    return document;
  }

  /// Load a routine with the steps that the camera can coach, and every template
  /// they reference.
  Future<RoutineDefinition> loadRoutine(String routineId) async {
    final RoutineDefinition? cached = _routines[routineId];
    if (cached != null) return cached;
    final Map<String, Object?> document = await _decode(
      '$routineAssetPrefix$routineId.json',
    );
    // Parsing validates the schema and that every exercise is registered in
    // the engine, so an unknown step fails here rather than mid-session.
    final RoutineDefinition stored = RoutineDefinition.fromJson(document);
    final RoutineDefinition routine = RoutineDefinition(
      routineId: stored.routineId,
      routineVersion: stored.routineVersion,
      displayName: stored.displayName,
      // A session cannot count an exercise that the camera does not coach.
      steps: <RoutineStepDefinition>[
        for (final RoutineStepDefinition step in stored.steps)
          if (motionExerciseById(step.exerciseId).isMeasurable) step,
      ],
    );
    for (final RoutineStepDefinition step in routine.steps) {
      await templateFor(step.exerciseId);
    }
    _routines[routineId] = routine;
    return routine;
  }

  /// Reference range and tempo the live engine will actually use, derived
  /// from the same template the analysis reads. Exposed so the UI never
  /// invents its own copy of a threshold.
  LiveExerciseCoachConfig configFor(String exerciseId) =>
      LiveExerciseCoachConfig.fromTemplateJson(template(exerciseId));

  Future<Map<String, Object?>> _decode(String assetKey) async {
    final String raw = await _assets.loadString(assetKey);
    final Object? document = jsonDecode(raw);
    if (document is! Map<String, Object?>) {
      throw FormatException('$assetKey is not a JSON object');
    }
    return document;
  }
}
