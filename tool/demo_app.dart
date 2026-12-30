import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:parkiwell/services/dose_changes.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/main.dart' as app;
import 'package:parkiwell/motion_coach/motion_analysis.dart';
import 'package:parkiwell/motion_coach/motion_coach_session.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_pose_bridge.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/motion_coach/motion_video_analyzer.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/utils/log_timestamp.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Runs the app with five weeks of sample records, for trying it out.
///
///     flutter run -t tool/demo_app.dart
///
/// Records go in only when the device has no profile, so nothing that
/// someone entered is replaced. Delete the app to start again. The records go
/// through the same calls as real ones and stay on the device.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kReleaseMode) throw StateError('Sample records are for debug builds.');
  final Singleton singleton = Singleton();
  await singleton.initialize();
  if (singleton.isCloudConfigured &&
      !const bool.fromEnvironment('DEMO_WITH_BACKEND')) {
    // Signing in uploads what a guest recorded, and these records are made up.
    throw StateError('Run the sample records without backend settings.');
  }
  final bool fill = !singleton.hasProfile;
  if (fill) await _addRecords(singleton);
  app.main();
  // Reading the exercise videos takes a few seconds, so the app opens first.
  if (fill) await _addMotionReports();
}

Future<void> _addRecords(Singleton singleton) async {
  final Random random = Random(7);
  final DateTime now = DateTime.now();
  final DateTime today = DateTime(now.year, now.month, now.day);
  String clock(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';

  await (await SharedPreferences.getInstance()).setBool(
    'parkiwell_main_tutorial_completed_v1',
    true,
  );
  await LegalAcceptance.shared.acceptTerms();
  await singleton.createLocalOnlyUser(displayName: 'Jordan');
  await singleton.setTherapyGoals(weeklySpeech: 3, weeklyPhysical: 4);

  // One dose is due now, so Home has something to do.
  final DateTime due = now.subtract(Duration(minutes: 10 + now.minute % 5));
  await singleton.saveSchedule(
    'Carbidopa-Levodopa',
    '25-100 mg, 1 tablet',
    'Everyday',
    doseTimes: '07:00,11:30,${clock(due)}',
  );
  await singleton.saveSchedule(
    'Rasagiline',
    '1 mg with breakfast',
    'Everyday',
    doseTimes: '08:00',
  );
  await singleton.saveSchedule(
    'Vitamin D',
    '1000 IU',
    'Every Monday, Wednesday, Friday',
    doseTimes: '08:00',
  );
  String idOf(String name) =>
      singleton.scheduleIDs[singleton.schedule.indexWhere(
        (row) => row.first == name,
      )];
  final String levodopa = idOf('Carbidopa-Levodopa');
  final String rasagiline = idOf('Rasagiline');

  for (int day = 34; day >= 0; day--) {
    final DateTime date = today.subtract(Duration(days: day));
    for (final (String id, int hour, int minute) in <(String, int, int)>[
      (levodopa, 7, 0),
      (rasagiline, 8, 0),
      (levodopa, 11, 30),
      if (day > 0) (levodopa, due.hour, due.minute),
    ]) {
      final DateTime slot = DateTime(
        date.year,
        date.month,
        date.day,
        hour,
        minute,
      );
      final int chance = random.nextInt(20);
      // Some doses have no record, as in real use.
      if (slot.isAfter(now) || chance == 0) continue;
      final DateTime taken = slot.add(Duration(minutes: random.nextInt(25)));
      await singleton.recordDose(
        id,
        mark: chance == 1 ? DoseMark.skipped : DoseMark.taken,
        now: now,
        slot: slot,
        takenAt: taken.isAfter(now) ? now : taken,
      );
    }
  }

  await CustomSymptomStore.shared.add('Handwriting');
  const List<String> severities = <String>['Mild', 'Moderate', 'Severe'];
  const List<String> symptoms = <String>[
    'Tremor',
    'Stiffness',
    'Tremor',
    'Slowness',
    'Handwriting',
    'Balance',
    'Tremor',
    'Freezing',
  ];
  for (int day = 33; day >= 0; day--) {
    if (day > 1 && random.nextInt(3) == 0) continue;
    final DateTime at = today.subtract(
      Duration(days: day, hours: -9, minutes: -random.nextInt(50)),
    );
    if (at.isAfter(now)) continue;
    // Tremor eases over the weeks, so the trend has a direction.
    final int level = day > 20
        ? 1 + random.nextInt(2)
        : random.nextInt(day > 8 ? 3 : 2);
    await singleton.saveLog(
      formatLogTimestamp(at),
      symptoms[day % symptoms.length],
      severities[level],
    );
  }

  for (final (int day, bool speech, String id) in const <(int, bool, String)>[
    (24, false, 'QbWyxn8XE-I'),
    (19, true, '0ndTdBnVwFY'),
    (12, false, 'QbWyxn8XE-I'),
    (9, true, 'fJXCDDZJLDg'),
    (3, true, '0ndTdBnVwFY'),
    (0, true, 'fJXCDDZJLDg'),
  ]) {
    final DateTime at = today.subtract(Duration(days: day, hours: -7));
    if (at.isAfter(now)) continue;
    speech
        ? await singleton.recordSpeechExerciseSession(id, completedAt: at)
        : await singleton.recordPhysicalExerciseSession(id, completedAt: at);
  }
}

/// Reads two exercise videos with the pose model and compares smaller and
/// larger versions of each movement with the guide. The reports are the
/// app's own.
Future<void> _addMotionReports() async {
  if (!motionCoachAvailable) return;
  final DateTime now = DateTime.now();
  for (final (String id, List<(int, double)> sessions)
      in const <(String, List<(int, double)>)>[
        (
          'seated_bilateral_lateral_arm_raise',
          <(int, double)>[(26, 0.5), (17, 0.62), (10, 0.74), (4, 0.85), (0, 1)],
        ),
        (
          'seated_bilateral_elbow_flexion',
          <(int, double)>[(15, 0.55), (6, 0.7), (2, 0.9)],
        ),
      ]) {
    final MotionExerciseDefinition exercise = motionExerciseById(id);
    final ByteData data = await rootBundle.load(exercise.demoVideoAsset!);
    final File file = File('${Directory.systemTemp.path}/sample_$id.mp4');
    await file.writeAsBytes(Uint8List.sublistView(data));
    final MotionVideoAnalysisEvent last = await MotionVideoAnalyzer()
        .analyze(file.path)
        .last;
    await file.delete();
    final MotionVideoAnalysis video =
        (last as MotionVideoAnalysisCompleted).analysis;
    for (final (int day, double size) in sessions) {
      final MotionVideoAnalysis moved = MotionVideoAnalysis(
        samples: _resized(video.samples, size),
        width: video.width,
        height: video.height,
        duration: video.duration,
        sourceDuration: video.sourceDuration,
        trimmed: false,
        otherPeopleVisible: false,
      );
      final MotionAnalysisResult result = await const MotionCoachAnalyzer()
          .analyze(
            frames: moved.framesFor(exercise.engineSpec),
            width: video.width,
            height: video.height,
            template: await MotionReferenceLibrary.shared.templateFor(id),
          );
      if (result.comparison == null) continue;
      final DateTime at = now.subtract(Duration(days: day, minutes: 40));
      final MotionSessionRecord record = MotionSessionRecord.fromMotionCheck(
        exerciseId: id,
        exerciseTitle: exercise.title,
        completedAt: at,
        assessed: true,
        coverage: result.coverage,
        targetRepetitions: exercise.minimumRecordingRepetitions,
        engineVersion: motionCoachEngineVersion,
        report: result.report,
        repetitions: <MotionSessionRep>[
          for (final rep in result.comparison!.repetitions)
            MotionSessionRep(
              index: rep.index,
              side: rep.side,
              romDeg: rep.romDeg,
              romPctOfReference: 100 * rep.rangeRatio,
              tempoSeconds: rep.durationS,
              overallScore: rep.score.overall,
            ),
        ],
      );
      await MotionSessionHistory.shared.add(record);
      await Singleton().recordMotionCoachSession(
        routineId: record.routineId,
        title: record.routineName,
        completedAt: at,
        recordId: record.id,
      );
    }
  }
}

/// The same movement at [size] times its distance from the resting pose.
List<MotionPoseSample> _resized(List<MotionPoseSample> samples, double size) {
  final List<MotionPoseLandmark> rest = samples
      .firstWhere((sample) => sample.detection.worldLandmarks != null)
      .detection
      .worldLandmarks!;
  return <MotionPoseSample>[
    for (final MotionPoseSample sample in samples)
      if (sample.detection.worldLandmarks case final List<MotionPoseLandmark> w)
        MotionPoseSample(
          frameWidth: sample.frameWidth,
          frameHeight: sample.frameHeight,
          detection: MotionPoseDetection(
            timestampMs: sample.detection.timestampMs,
            normalizedLandmarks: sample.detection.normalizedLandmarks,
            inferenceMs: sample.detection.inferenceMs,
            poseCount: sample.detection.poseCount,
            worldLandmarks: <MotionPoseLandmark>[
              for (int i = 0; i < w.length; i++)
                MotionPoseLandmark(
                  x: rest[i].x + (w[i].x - rest[i].x) * size,
                  y: rest[i].y + (w[i].y - rest[i].y) * size,
                  z: rest[i].z + (w[i].z - rest[i].z) * size,
                  visibility: w[i].visibility,
                  presence: w[i].presence,
                ),
            ],
          ),
        )
      else
        sample,
  ];
}
