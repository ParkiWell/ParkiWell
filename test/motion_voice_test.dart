import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_cue_speaker.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_session_cue.dart';
import 'package:parkiwell/motion_coach/motion_voice_clips.dart';
import 'package:parkiwell/motion_coach/motion_voice_lines.dart';
import 'package:video_player/video_player.dart';

/// A Dart string literal, with the literals that directly follow it.
final RegExp _literals = RegExp(
  r"""(?:'(?:[^'\\\n]|\\.)*'\s*)+|(?:"(?:[^"\\\n]|\\.)*"\s*)+""",
);

Iterable<String> _stringsIn(String source) => _literals
    .allMatches(source.replaceAll(RegExp(r'^\s*//.*$', multiLine: true), ''))
    .map(
      (Match match) => match[0]!
          .replaceAll(RegExp(r"""['"]\s*['"]"""), '')
          .trim()
          .replaceAll(RegExp(r"""^['"]|['"]$"""), ''),
    );

/// The source between [start] and the first [end] after it.
String _between(String source, String start, String end) {
  final int from = source.indexOf(start);
  expect(from, isNonNegative, reason: 'could not find $start');
  return source.substring(from, source.indexOf(end, from));
}

class _FakeClip extends VideoPlayerController {
  _FakeClip(super.dataSource, this.log) : super.asset();

  final List<String> log;
  final Completer<void> opened = Completer<void>();

  void open() {
    value = value.copyWith(isInitialized: true);
    opened.complete();
  }

  void end() => value = value.copyWith(isCompleted: true);

  @override
  Future<void> initialize() => opened.future;

  @override
  Future<void> play() async => log.add('play $dataSource');

  @override
  Future<void> pause() async => log.add('pause $dataSource');

  @override
  // The real controller releases a platform player that a test has none of.
  // ignore: must_call_super
  Future<void> dispose() async => log.add('dispose $dataSource');
}

class _FakePlayer extends MotionClipPlayer {
  final List<String> played = <String>[];
  int stops = 0;
  Object? error;

  @override
  Future<void> play(String asset) async {
    if (error case final Object error) throw error;
    played.add(asset);
  }

  @override
  void stop() => stops += 1;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('every sentence that the coach can say', () {
    late Map<String, String> clips;
    final Set<String> lines = coachVoiceLines();

    setUpAll(() async => clips = await loadVoiceClips());

    test('has a recording, and every recording is of such a sentence', () {
      const String hint =
          'Run scripts/build-coach-voice.py to record what changed.';
      // The phone's own voice reads these until they are recorded.
      final Set<String> unrecorded = <String>{
        for (final MotionExerciseDefinition exercise in motionExerciseCatalog)
          exercise.instructions,
        seatedKneeExtensionExercise.setupHint,
        standingHeelRaiseExercise.setupHint,
        supportedShallowKneeBendExercise.setupHint,
      };
      expect(lines.difference(clips.keys.toSet()), unrecorded, reason: hint);
      expect(clips.keys.toSet().difference(lines), isEmpty, reason: hint);
      final Set<String> files = Directory('assets/motion/voice')
          .listSync()
          .map((FileSystemEntity file) => file.path)
          .where((String path) => path.endsWith('.m4a'))
          .toSet();
      expect(clips.values.toSet(), files, reason: hint);
      expect(clips.values.toSet(), hasLength(clips.length));
    });

    test('is small enough to ship', () async {
      int bytes = 0;
      for (final String asset in clips.values) {
        final ByteData clip = await rootBundle.load(asset);
        expect(clip.lengthInBytes, greaterThan(2000), reason: asset);
        bytes += clip.lengthInBytes;
      }
      expect(bytes, lessThan(4 * 1000 * 1000));
    });

    // The next tests read the source of the places that speak, so a new or a
    // reworded sentence cannot ship without a recording.

    test('covers what the session screen says', () {
      final Map<String, Iterable<String>> composed = <String, Iterable<String>>{
        '_exercise.instructions': motionExerciseCatalog.map(
          (MotionExerciseDefinition exercise) => exercise.instructions,
        ),
        '_exercise.setupHint': motionExerciseCatalog.map(
          (MotionExerciseDefinition exercise) => exercise.setupHint,
        ),
        'restLine(_exercise)': motionExerciseCatalog.map(restLine),
        'countLine(_controller.completedRepetitions)': <String>[
          for (int count = 1; count <= _mostRepetitions; count += 1)
            countLine(count),
        ],
        'tip.sentence': <String>[
          for (final MotionMessage tip in <MotionMessage>[
            ...motionPictureTips,
            motionMayStop,
          ])
            tip.sentence,
        ],
      };
      final String source = File(
        'lib/motion_coach/motion_session_screen.dart',
      ).readAsStringSync();
      final Iterable<String> said =
          RegExp(
            r'\.say(?:Next)?\(((?:[^()]|\([^()]*\))*)\)',
          ).allMatches(source).expand((Match call) {
            for (final String expression in composed.keys) {
              if (call[1]!.contains(expression)) return composed[expression]!;
            }
            final Iterable<String> strings = _stringsIn(call[1]!);
            expect(
              strings.isNotEmpty || call[1]!.trim() == 'cue.text',
              isTrue,
              reason: 'This test cannot tell what ${call[0]} says.',
            );
            return strings;
          });
      expect(said, isNotEmpty);
      expect(lines, containsAll(said.toSet()));
    });

    test('covers the framing guidance', () {
      final String source = File(
        'lib/motion_coach/motion_session_framing.dart',
      ).readAsStringSync();
      final Iterable<String> parts = _stringsIn(
        _between(source, 'String _name(', '};'),
      );
      final Iterable<String> guidance = _stringsIn(
        _between(source, 'final String text = switch', '};'),
      );
      expect(parts, isNotEmpty);
      expect(guidance, isNotEmpty);
      expect(
        lines,
        containsAll(
          RegExp(r"spoken: '([^']+)'").allMatches(source).map((m) => m[1]),
        ),
      );
      for (final String text in guidance) {
        if (text.contains(r'${_name(hidden)}')) {
          for (final String part in parts) {
            expect(lines, contains(text.replaceAll(r'${_name(hidden)}', part)));
          }
        } else {
          expect(lines, contains(text));
        }
      }
    });

    test('covers the engine cues', () {
      final Iterable<String> sentences = _stringsIn(
        File(
          'packages/motion_engine/lib/src/live_exercise_coach.dart',
        ).readAsStringSync(),
      ).where((String text) => RegExp(r'^[A-Z].*\s.*[.?!]$').hasMatch(text));
      expect(sentences.length, greaterThan(15));
      expect(lines, containsAll(sentences));
      for (final ExerciseSpec spec in exerciseRegistry.values) {
        final ExerciseWording wording = wordingFor(spec.exerciseId);
        expect(
          lines,
          containsAll(<String>[
            spec.cues.amplitude,
            spec.cues.tempo,
            spec.cues.smoothness,
            spec.cues.positive,
            wording.expectedCue,
            wording.bothSidesCue,
          ]),
        );
      }
    });
  });

  group('the speaker', () {
    const MethodChannel channel = MethodChannel('flutter_tts');
    late _FakePlayer player;
    late List<MethodCall> engineCalls;
    late PlatformMotionCueSpeaker speaker;
    Iterable<String> calls() =>
        engineCalls.map((MethodCall call) => call.method);

    setUp(() {
      player = _FakePlayer();
      engineCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            engineCalls.add(call);
            return call.method == 'getVoices'
                ? <Object?>[
                    <Object?, Object?>{'name': 'Ava', 'locale': 'en-US'},
                  ]
                : 1;
          });
      speaker = PlatformMotionCueSpeaker(engine: FlutterTts(), clips: player);
    });

    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    test('plays the recording and leaves the system voice alone', () async {
      await speaker.speak('Your session has ended.');
      expect(player.played.single, endsWith('.m4a'));
      expect(calls(), isNot(contains('speak')));
    });

    test('uses the system voice for a sentence without a recording', () async {
      await speaker.speak('A sentence nobody recorded.');
      expect(player.played, isEmpty);
      expect(engineCalls.last.method, 'speak');
      await speaker.stop();
      expect(engineCalls.last.method, 'stop');
    });

    test('uses the system voice when a recording does not play', () async {
      player.error = PlatformException(code: 'VideoError');
      await speaker.speak('Your session has ended.');
      expect(engineCalls.last.method, 'speak');
    });

    test('says only the newest of two sentences', () async {
      await Future.wait(<Future<void>>[
        speaker.speak('Your session has ended.'),
        speaker.speak('Repetition counted.'),
      ]);
      expect(player.played, hasLength(1));
      expect(
        player.played.single,
        (await loadVoiceClips())['Repetition counted.'],
      );
    });

    test('says nothing after a stop or once it is disposed', () async {
      final Future<void> pending = speaker.speak('Your session has ended.');
      await speaker.stop();
      await pending;
      await speaker.dispose();
      await speaker.speak('Repetition counted.');
      expect(player.played, isEmpty);
      expect(calls(), isNot(contains('speak')));
      expect(player.stops, greaterThanOrEqualTo(2));
    });
  });

  group('the clip player', () {
    late List<String> log;
    late Map<String, _FakeClip> opened;
    late MotionClipPlayer player;

    setUp(() {
      log = <String>[];
      opened = <String, _FakeClip>{};
      player = MotionClipPlayer(
        openAsset: (String asset) => opened[asset] = _FakeClip(asset, log),
      );
    });

    test('silences the current clip when a new one takes its place', () async {
      final Future<void> first = player.play('a');
      opened['a']!.open();
      await first;
      unawaited(player.play('b'));
      await pumpEventQueue();
      expect(log, <String>['play a', 'pause a', 'dispose a']);
      opened['b']!.open();
      await pumpEventQueue();
      expect(log.last, 'play b');
    });

    test('never starts a clip that was stopped while it opened', () async {
      final Future<void> pending = player.play('a');
      player.stop();
      opened['a']!.open();
      await pending;
      await pumpEventQueue();
      expect(log, <String>['pause a', 'dispose a']);
    });

    test('releases a clip that has ended', () async {
      final Future<void> first = player.play('a');
      opened['a']!.open();
      await first;
      opened['a']!.end();
      await pumpEventQueue();
      expect(log, <String>['play a', 'pause a', 'dispose a']);
    });

    test('releases a clip that does not open, and reports it', () async {
      final Future<void> pending = player.play('a');
      opened['a']!.opened.completeError(PlatformException(code: 'VideoError'));
      await expectLater(pending, throwsA(isA<PlatformException>()));
      await pumpEventQueue();
      expect(log, <String>['dispose a']);
    });
  });

  test('the manifest names the voice and its licence', () async {
    final Map<String, Object?> manifest =
        jsonDecode(
              await rootBundle.loadString('assets/motion/voice/manifest.json'),
            )
            as Map<String, Object?>;
    expect(manifest['voice'], isNotEmpty);
    expect(manifest['license'], 'Apache-2.0');
  });
}

/// The longest exercise, alone or in a routine.
final int _mostRepetitions = motionExerciseCatalog
    .map((MotionExerciseDefinition e) => e.maximumRecordingRepetitions)
    .reduce(math.max);
