import 'exercise_specs.dart';
import 'metrics.dart';
import 'models.dart';
import 'session_signals.dart';

const String filterName = 'butterworth_sosfiltfilt_segmented';
const String filterVersion = '1';

AnalysisDocument analyzePoseDocuments(
  Map<String, Object?> poseStreamJson,
  Map<String, Object?> exerciseTemplateJson, {
  required String engineVersion,
}) =>
    analyzePoseStream(
      PoseStream.fromJson(poseStreamJson),
      ExerciseTemplate.fromJson(exerciseTemplateJson),
      engineVersion: engineVersion,
    );

AnalysisDocument analyzePoseStream(
  PoseStream poseStream,
  ExerciseTemplate exerciseTemplate, {
  required String engineVersion,
}) {
  _validatePoseCompatibility(poseStream, exerciseTemplate);
  final ExerciseSpec spec;
  try {
    spec = exerciseSpecById(exerciseTemplate.exerciseId);
  } on ArgumentError {
    throw UnsupportedError(
      'unknown exercise: ${exerciseTemplate.exerciseId}',
    );
  }
  if (exerciseTemplate.primarySignal != spec.primarySignal) {
    throw UnsupportedError(
      'template primary signal ${exerciseTemplate.primarySignal} does not '
      'match the registered specification ${spec.primarySignal} '
      'for ${exerciseTemplate.exerciseId}',
    );
  }
  final SessionSignals signals = conditionSession(
    poseStream,
    exerciseTemplate,
    spec,
  );
  final Map<String, Object?> provenance = <String, Object?>{
    'pose_model': <String, Object?>{
      'runtime': poseStream.poseModel.runtime,
      'model': poseStream.poseModel.model,
      'version': poseStream.poseModel.version,
      'coordinate_space': poseStream.poseModel.coordinateSpace,
    },
    'camera': <String, Object?>{
      'orientation': poseStream.camera.orientation,
      'mirrored': poseStream.camera.mirrored,
      'width': poseStream.camera.width,
      'height': poseStream.camera.height,
    },
    'filter': <String, Object?>{
      'name': filterName,
      'version': filterVersion,
      'cutoff_hz': signals.cutoffHz,
      'order': filterOrder,
      'maximum_interpolated_gap_frames': signals.maximumInterpolatedGapFrames,
    },
  };
  return analyzeSession(
    features: signals.features,
    timestampsMs: signals.timestampsMs,
    coverage: signals.coverage,
    spec: spec,
    templateVersion: exerciseTemplate.templateVersion,
    referenceRomDeg: exerciseTemplate.referenceRomDeg,
    referenceTempoS: exerciseTemplate.referenceTempoS,
    engineVersion: engineVersion,
    provenance: provenance,
  );
}

void _validatePoseCompatibility(
  PoseStream stream,
  ExerciseTemplate template,
) {
  final PoseModelContract actual = stream.poseModel;
  final PoseModelContract expected = template.poseContract;
  if (actual.model != expected.model) {
    throw const FormatException('pose model does not match template');
  }
  if (actual.version != expected.version) {
    throw const FormatException('pose model version does not match template');
  }
  if (actual.coordinateSpace != expected.coordinateSpace) {
    throw const FormatException(
        'pose coordinate space does not match template');
  }
  if (!template.allowedOrientations.contains(stream.camera.orientation)) {
    throw const FormatException(
        'camera orientation is not allowed by template');
  }
}
