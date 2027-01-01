/// Sample records for the demo build and for the store screens.
library;

import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:parkiwell/config/backend_config.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/motion_coach/motion_analysis.dart';
import 'package:parkiwell/motion_coach/motion_coach_session.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_pose_bridge.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/motion_coach/motion_video_analyzer.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/services/dose_changes.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/utils/log_timestamp.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Makes a profile with five weeks of records, and returns false when the
/// device already has a profile.
///
/// The records go through the same calls as real ones and stay on the device.
/// Signing in uploads what a guest recorded, so a build with a backend is
/// refused unless [allowsBackend] is true.
Future<bool> openSampleProfile({bool allowsBackend = false}) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kReleaseMode) throw StateError('Sample records are for debug builds.');
  if (BackendConfig.isCloudBackendEnabled && !allowsBackend) {
    throw StateError('Run the sample records without backend settings.');
  }
  final Singleton singleton = Singleton();
  await singleton.initialize();
  if (singleton.hasProfile) return false;
  await _addRecords(singleton);
  return true;
}

/// Days before today, the time, the symptom, and the stored severity. The
/// severity goes up and down without a trend, because the app makes no claim
/// about its effect on symptoms.
const List<(int, int, int, String, String)> _symptoms =
    <(int, int, int, String, String)>[
      (34, 8, 40, 'Tremor', 'Mild'),
      (33, 17, 15, 'Stiffness', 'Moderate'),
      (31, 10, 5, 'Tremor', 'Moderate'),
      (30, 14, 20, 'Slowness', 'Mild'),
      (28, 9, 10, 'Tremor', 'Moderate'),
      (28, 19, 30, 'Stiffness', 'Mild'),
      (26, 11, 45, 'Tremor', 'Mild'),
      (25, 16, 0, 'Handwriting', 'Mild'),
      (23, 8, 55, 'Tremor', 'Severe'),
      (22, 20, 10, 'Sleep', 'Moderate'),
      (21, 13, 30, 'Tremor', 'Mild'),
      (19, 9, 25, 'Stiffness', 'Moderate'),
      (18, 15, 40, 'Tremor', 'Mild'),
      (17, 10, 15, 'Balance', 'Mild'),
      (16, 18, 20, 'Tremor', 'Moderate'),
      (15, 9, 0, 'Slowness', 'Moderate'),
      (13, 9, 35, 'Tremor', 'Mild'),
      (12, 16, 50, 'Stiffness', 'Mild'),
      (11, 11, 10, 'Tremor', 'Moderate'),
      (9, 8, 45, 'Tremor', 'Moderate'),
      (9, 19, 15, 'Slowness', 'Moderate'),
      (7, 14, 5, 'Tremor', 'Very Mild'),
      (6, 10, 30, 'Handwriting', 'Mild'),
      (5, 17, 40, 'Tremor', 'Mild'),
      (4, 9, 20, 'Stiffness', 'Moderate'),
      (2, 12, 15, 'Tremor', 'Moderate'),
      (1, 18, 5, 'Slowness', 'Mild'),
      (0, 9, 19, 'Tremor', 'Mild'),
    ];

/// Videos to follow along with. Talks count toward no weekly goal.
const List<(int, bool, String)> _videos = <(int, bool, String)>[
  (23, false, 'AZV3_NfcpVs'),
  (16, true, 'dzKy4vKp5_I'),
  (12, false, 'AZV3_NfcpVs'),
  (9, true, 'dzKy4vKp5_I'),
  (5, true, 'dzKy4vKp5_I'),
  (2, false, 'AZV3_NfcpVs'),
  (1, false, 'AZV3_NfcpVs'),
  (1, true, 'dzKy4vKp5_I'),
];

Future<void> _addRecords(Singleton singleton) async {
  final Random random = Random(7);
  final DateTime now = DateTime.now();
  DateTime daysAgo(int days, int hour, int minute) =>
      DateTime(now.year, now.month, now.day - days, hour, minute);
  String clock(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';

  final SharedPreferences preferences = await SharedPreferences.getInstance();
  await preferences.setBool('parkiwell_main_tutorial_completed_v1', true);
  await LegalAcceptance.shared.acceptTerms();
  await singleton.createLocalOnlyUser(displayName: 'Jordan');
  await singleton.setTherapyGoals(weeklySpeech: 3, weeklyPhysical: 4);

  // One dose is due now, so Home has something to do. The others are three and
  // a half hours apart during the day: at 9:41 AM the doses are at 6:00, 9:30,
  // 1:00, 4:30, and 8:00.
  final DateTime due = now.subtract(Duration(minutes: 10 + now.minute % 5));
  final List<DateTime> doses =
      <DateTime>[
        for (int n = -6; n <= 6; n++) due.add(Duration(minutes: 210 * n)),
      ].where((at) {
        final bool isDaytime = at.hour >= 6 && at.hour < 22;
        return at == due || (at.day == now.day && isDaytime);
      }).toList();
  final String? levodopa = await singleton.saveSchedule(
    'Carbidopa-Levodopa',
    '25-100 mg, 1 tablet',
    'Everyday',
    doseTimes: doses.map(clock).join(','),
  );
  final String? rasagiline = await singleton.saveSchedule(
    'Rasagiline',
    '1 mg, 1 tablet',
    'Everyday',
    doseTimes: '08:00',
  );
  final String? vitaminD = await singleton.saveSchedule(
    'Vitamin D',
    '1000 IU',
    'Every Monday, Wednesday, Friday',
    doseTimes: '08:00',
  );

  for (int day = 34; day >= 0; day--) {
    final int weekday = daysAgo(day, 12, 0).weekday;
    for (final (String? id, int hour, int minute) in <(String?, int, int)>[
      for (final DateTime dose in doses)
        if (day > 0 || dose.isBefore(due)) (levodopa, dose.hour, dose.minute),
      (rasagiline, 8, 0),
      if (weekday.isOdd && weekday < 6) (vitaminD, 8, 0),
    ]) {
      final DateTime slot = daysAgo(day, hour, minute);
      // Some earlier doses have no record, as in real use.
      final int chance = day == 0 ? 2 : random.nextInt(20);
      final DateTime taken = slot.add(Duration(minutes: random.nextInt(12)));
      if (slot.isAfter(now) || chance == 0) continue;
      await singleton.recordDose(
        id!,
        mark: chance == 1 || (day == 0 && id == vitaminD)
            ? DoseMark.skipped
            : DoseMark.taken,
        now: now,
        slot: slot,
        takenAt: taken.isAfter(now) ? now : taken,
      );
    }
  }

  await CustomSymptomStore.shared.add('Handwriting');
  for (final (int day, int hour, int minute, String name, String severity)
      in _symptoms) {
    final DateTime at = daysAgo(day, hour, minute);
    if (at.isAfter(now)) continue;
    await singleton.saveLog(formatLogTimestamp(at), name, severity);
  }

  for (final (int day, bool isSpeech, String id) in _videos) {
    final DateTime at = daysAgo(day, 7, 20);
    isSpeech
        ? await singleton.recordSpeechExerciseSession(id, completedAt: at)
        : await singleton.recordPhysicalExerciseSession(id, completedAt: at);
  }
}

/// Reads two exercise videos with the pose model and compares versions of each
/// movement, some smaller than the video, with the demonstration. The reports are the
/// app's own.
Future<void> addSampleMotionReports() async {
  if (!motionCoachAvailable) return;
  final DateTime now = DateTime.now();
  for (final (String id, List<(int, double)> sessions)
      in const <(String, List<(int, double)>)>[
        (
          'seated_bilateral_lateral_arm_raise',
          <(int, double)>[(24, 0.93), (17, 0.88), (11, 0.95), (4, 0.9)],
        ),
        (
          'seated_bilateral_elbow_flexion',
          <(int, double)>[(20, 0.94), (9, 0.89), (2, 0.92)],
        ),
      ]) {
    final MotionExerciseDefinition exercise = motionExerciseById(id);
    final File clip = await exerciseClip(exercise);
    final MotionVideoAnalysis video = await measureClip(clip);
    await clip.delete();
    for (final (int day, double size) in sessions) {
      final MotionVideoAnalysis moved = resizedMovement(video, size);
      final MotionAnalysisResult result = await const MotionCoachAnalyzer()
          .analyze(
            frames: moved.frames,
            template: await MotionReferenceLibrary.shared.templateFor(id),
          );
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
          for (final rep in result.comparison.repetitions)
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

/// Copies the reference video of [exercise] to a file that players can open. The
/// app empties its temporary folders when it starts, so the copy is elsewhere.
Future<File> exerciseClip(MotionExerciseDefinition exercise) async {
  final ByteData data = await rootBundle.load(exercise.demoVideoAsset!);
  final Directory folder = await getApplicationSupportDirectory();
  await folder.create(recursive: true);
  final File file = File('${folder.path}/sample_${exercise.exerciseId}.mp4');
  return file.writeAsBytes(Uint8List.sublistView(data));
}

/// Measures the poses in the video at [clip].
Future<MotionVideoAnalysis> measureClip(File clip) async {
  final MotionVideoAnalysisEvent last = await MotionVideoAnalyzer()
      .analyze(clip.path)
      .last;
  return (last as MotionVideoAnalysisCompleted).analysis;
}

/// The same movement at [size] times its distance from the resting pose, as a
/// person with a smaller or larger range would perform it.
MotionVideoAnalysis resizedMovement(MotionVideoAnalysis video, double size) =>
    MotionVideoAnalysis(
      samples: _resized(video.samples, size),
      width: video.width,
      height: video.height,
      duration: video.duration,
      sourceDuration: video.sourceDuration,
      trimmed: false,
      otherPeopleVisible: false,
    );

List<MotionPoseSample> _resized(List<MotionPoseSample> samples, double size) {
  final MotionPoseDetection rest = samples
      .firstWhere((sample) => sample.detection.worldLandmarks != null)
      .detection;
  // The report measures the world landmarks and draws the normalized ones, so
  // both have to show the same movement.
  List<MotionPoseLandmark>? scaled(
    List<MotionPoseLandmark>? marks,
    List<MotionPoseLandmark>? from,
  ) => marks == null || from == null
      ? marks
      : <MotionPoseLandmark>[
          for (int i = 0; i < marks.length; i++)
            MotionPoseLandmark(
              x: from[i].x + (marks[i].x - from[i].x) * size,
              y: from[i].y + (marks[i].y - from[i].y) * size,
              z: from[i].z + (marks[i].z - from[i].z) * size,
              visibility: marks[i].visibility,
              presence: marks[i].presence,
            ),
        ];
  return <MotionPoseSample>[
    for (final MotionPoseSample sample in samples)
      MotionPoseSample(
        frameWidth: sample.frameWidth,
        frameHeight: sample.frameHeight,
        detection: MotionPoseDetection(
          timestampMs: sample.detection.timestampMs,
          normalizedLandmarks: scaled(
            sample.detection.normalizedLandmarks,
            rest.normalizedLandmarks,
          ),
          inferenceMs: sample.detection.inferenceMs,
          poseCount: sample.detection.poseCount,
          worldLandmarks: scaled(
            sample.detection.worldLandmarks,
            rest.worldLandmarks,
          ),
        ),
      ),
  ];
}
