/// The reference performance that a person's movement is compared with.
library;

import 'dart:math' as math;

import 'exercise_specs.dart';
import 'phase_timing.dart';
import 'segmentation.dart';

/// Where the numbers in an exercise template come from.
enum ReferenceProvenance {
  /// Measured from video of a person performing the exercise.
  measuredFootage,

  /// Produced by an idealized model that no footage has verified.
  draftModel,
}

final class ReferenceMotion {
  const ReferenceMotion({
    required this.exerciseId,
    required this.displayName,
    required this.provenance,
    required this.sourceTitle,
    required this.romDeg,
    required this.tempoS,
    required this.timing,
    required this.primarySignal,
    required this.samplingHz,
    required this.series,
  });

  /// Read the reference from a raw `exercise-template.v1` document.
  factory ReferenceMotion.fromTemplate(Map<String, Object?> template) {
    final String primary = template['primary_signal']! as String;
    final Map<String, Object?> rep = template['rep']! as Map<String, Object?>;
    final double romDeg = (((rep['rom_deg']! as Map<String, Object?>)[primary]!
            as Map<String, Object?>)['median']! as num)
        .toDouble();
    final Map<String, Object?> tempo = rep['tempo_s']! as Map<String, Object?>;
    double tempoS = (tempo['median']! as num).toDouble();
    final Map<String, Object?> reference =
        template['reference_series']! as Map<String, Object?>;
    final double samplingHz = (reference['sampling_hz']! as num).toDouble();
    final Map<String, List<double>> series = <String, List<double>>{
      for (final MapEntry<String, Object?> entry
          in (reference['features']! as Map<String, Object?>).entries)
        entry.key: <double>[
          for (final Object? value in entry.value! as List<Object?>)
            (value! as num).toDouble(),
        ],
    };
    final Map<String, Object?>? review =
        template['review'] as Map<String, Object?>?;
    final ReferenceProvenance provenance = review?['status'] == 'measured'
        ? ReferenceProvenance.measuredFootage
        : ReferenceProvenance.draftModel;
    final List<double> primarySeries = series[primary]!;
    final List<double> timestampsMs = <double>[
      for (int index = 0; index < primarySeries.length; index += 1)
        1000 * index / samplingHz,
    ];
    if (provenance == ReferenceProvenance.draftModel) {
      // Draft templates store the length of the whole cycle. Repetitions are
      // timed between threshold crossings, so the reference has to be too.
      final List<RepBoundary> repetitions = segmentReps(
        primarySeries,
        timestampsMs,
        SegmentationConfig(referenceRomDeg: romDeg, referenceTempoS: tempoS),
      );
      if (repetitions.length == 1) {
        tempoS = repetitions.single.durationS;
      }
    }
    return ReferenceMotion(
      exerciseId: template['exercise_id'] as String? ?? '',
      displayName: template['display_name'] as String? ?? '',
      provenance: provenance,
      sourceTitle:
          (review?['source'] as Map<String, Object?>?)?['title'] as String?,
      romDeg: romDeg,
      tempoS: tempoS,
      timing: measurePhases(primarySeries, timestampsMs),
      primarySignal: primary,
      samplingHz: samplingHz,
      series: series,
    );
  }

  final String exerciseId;
  final String displayName;
  final ReferenceProvenance provenance;

  /// Title of the source video, when the reference was measured.
  final String? sourceTitle;
  final double romDeg;

  /// Seconds between the start and return thresholds of one repetition.
  final double tempoS;
  final PhaseTiming? timing;
  final String primarySignal;
  final double samplingHz;

  /// One reference repetition for every tracked feature, in degrees.
  final Map<String, List<double>> series;

  bool get isMeasured => provenance == ReferenceProvenance.measuredFootage;

  double get durationS => series[primarySignal]!.length / samplingHz;

  /// Reference height at [phase], where 0 is rest and 1 is the full range.
  ///
  /// [phase] runs from 0 to 1 over one complete repetition.
  double heightAt(double phase) {
    final List<double> values = series[primarySignal]!;
    final double position = phase.clamp(0.0, 1.0) * (values.length - 1);
    final int index = position.floor();
    final double value = index + 1 >= values.length
        ? values.last
        : values[index] +
            (values[index + 1] - values[index]) * (position - index);
    final double low = values.reduce(math.min);
    final double span = values.reduce(math.max) - low;
    return span <= 0 ? 0 : (value - low) / span;
  }
}

/// Registered specification behind a reference.
ExerciseSpec specFor(ReferenceMotion reference) =>
    exerciseSpecById(reference.exerciseId);
