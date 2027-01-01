/// Counts the repetitions of synthetic people, and prints a table of them.
///
/// Run `dart run test/support/counting_table.dart` from packages/motion_engine.
library;

import 'dart:io';

import 'package:motion_engine/motion_engine.dart';

import 'motion_fixtures.dart';
import 'people.dart';

/// Repetitions that the live coach counts in [frames].
///
/// The first [waitMs] are the countdown, in which the coach only watches.
int countedLive(String exerciseId, List<PoseFrame> frames, {int waitMs = 0}) {
  final LiveExerciseCoach coach = LiveExerciseCoach(
    exerciseSpecById(exerciseId),
    LiveExerciseCoachConfig.fromTemplateJson(templateFor(exerciseId)),
  );
  bool waits(PoseFrame frame) => frame.timestampMs < waitMs;
  if (waitMs > 0) coach.watchRest(frames.where(waits));
  frames.skipWhile(waits).forEach(coach.addFrame);
  coach.finish();
  return coach.completedRepetitions.length;
}

/// Repetitions that the report counts in [frames].
int countedInReport(String exerciseId, List<PoseFrame> frames) =>
    compareToReference(
      frames: frames,
      template: templateFor(exerciseId),
    ).countedRepetitions;

void main() {
  const List<double> ranges = <double>[0.15, 0.25, 0.4, 0.6, 1];
  const List<double> paces = <double>[0.5, 1, 2, 4];
  const int seeds = 5;
  void row(String name, Iterable<String> cells) => stdout.writeln(
        name.padRight(38) + cells.map((String cell) => cell.padLeft(9)).join(),
      );

  stdout.writeln(
    'Share of the repetitions that count, live/report, at '
    '${paces.join(', ')} times the duration of the reference.',
  );
  row('Range of the reference', <String>[
    for (final double range in ranges) '${(100 * range).round()}%',
  ]);
  for (final String id in <String>[...measuredExercises, march]) {
    row(id, <String>[
      for (final double range in ranges)
        () {
          int live = 0;
          int report = 0;
          int real = 0;
          for (final double pace in paces) {
            for (int seed = 1; seed <= seeds; seed += 1) {
              final Person person =
                  Person(range: range, pace: pace, seed: seed);
              final List<PoseFrame> frames = perform(id, person);
              live += countedLive(id, frames);
              report += countedInReport(id, frames);
              real += person.repetitions;
            }
          }
          int share(int counted) => (100 * counted / real).round();
          return '${share(live)}/${share(report)}';
        }(),
    ]);
  }

  stdout.writeln(
    '\nCounts in a minute without a repetition, with the countdown watched.',
  );
  const Map<String, Person> still = <String, Person>{
    'still': Person(),
    'noise x2': Person(noise: 2),
    'tremor 5': Person(tremorDeg: 5),
    'shake 2': Person(shakeDeg: 2),
  };
  row('', still.keys);
  for (final String id in <String>[...measuredExercises, march]) {
    row(id, <String>[
      for (final Person person in still.values)
        () {
          int counted = 0;
          for (int seed = 1; seed <= seeds; seed += 1) {
            counted += countedLive(
              id,
              move(
                id,
                seconds: 63.5,
                height: (_) => (0, 0),
                person: person.withSeed(seed),
              ),
              waitMs: 3500,
            );
          }
          return (counted / seeds).toStringAsFixed(1);
        }(),
    ]);
  }
}
