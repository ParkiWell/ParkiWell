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
import 'package:parkiwell/motion_coach/motion_session_words.dart';
import 'package:parkiwell/motion_coach/motion_voice_clips.dart';
import 'package:parkiwell/motion_coach/motion_voice_lines.dart';
import 'package:video_player/video_player.dart';

/// What `voice.say(` and `voice.sayNext(` get in [file], without the patience of
/// a sentence.
Iterable<String> _saidIn(String file) sync* {
  final String source = File('lib/motion_coach/$file').readAsStringSync();
  for (final Match call in RegExp(r'\.say(?:Next)?\(').allMatches(source)) {
    int depth = 1;
    int end = call.end;
    while (depth > 0) {
      depth += switch (source[end]) {
        '(' => 1,
        ')' => -1,
        _ => 0,
      };
      end += 1;
    }
    yield source
        .substring(call.end, end - 1)
        .split(RegExp(r',\s*(?://.*\s*)?patience:'))
        .first
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r', ?$'), '')
        .trim();
  }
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
      final Set<String> unrecorded = File(
        'test/fixtures/voice-lines-without-recording.txt',
      ).readAsLinesSync().where((String line) => line.isNotEmpty).toSet();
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
      expect(bytes, lessThan(5 * 1000 * 1000));
    });

    // This reads the source of the places that speak, so a new sentence cannot
    // ship without a recording. Every sentence has a name, and a name that is
    // not here fails the test.
    test('has a place in the list', () {
      final List<MotionExerciseDefinition> coached = measurableExercises;
      Iterable<String> ofEach(
        Iterable<String> Function(MotionExerciseDefinition exercise) read,
      ) => coached.expand(read);
      final Map<String, Iterable<String>> named = <String, Iterable<String>>{
        'SessionLines.inPosition': <String>[SessionLines.inPosition],
        'SessionLines.startsByItself': <String>[SessionLines.startsByItself],
        'SessionLines.startsWhenPlaced': <String>[
          SessionLines.startsWhenPlaced,
        ],
        'SessionLines.countdown': <String>[SessionLines.countdown],
        'SessionLines.goOn': <String>[SessionLines.goOn],
        'end': <String>[SessionLines.endsSoon, SessionLines.endsUnlessMoving],
        'SessionLines.ended': <String>[SessionLines.ended],
        'SessionLines.routineDone': <String>[SessionLines.routineDone],
        '_controller.seesHands ? SessionLines.readyForHand '
            ': SessionLines.readyForTap': <String>[
          SessionLines.readyForHand,
          SessionLines.readyForTap,
        ],
        'TutorialLines.sign': <String>[TutorialLines.sign],
        'TutorialLines.goOn': <String>[TutorialLines.goOn],
        'TutorialLines.pause': <String>[TutorialLines.pause],
        'TutorialLines.done': <String>[TutorialLines.done],
        'countLine(_controller.completedRepetitions)': <String>[
          for (int count = 1; count <= _mostRepetitions; count += 1)
            countLine(count),
        ],
        'countLine(last)': <String>[countLine(_mostRepetitions)],
        'completedLine(1)': <String>[completedLine(1)],
        'completedLine(last)': ofEach(
          (exercise) => <String>[
            completedLine(exercise.maximumRecordingRepetitions),
          ],
        ),
        'restLine(_exercise)': ofEach(
          (exercise) => <String>[restLine(exercise)],
        ),
        '_exercise.setupHint': ofEach(
          (exercise) => <String>[exercise.setupHint],
        ),
        '_controller.live.instructionFor(half)': ofEach(
          (exercise) => <String>[
            exercise.goingOut,
            exercise.goingOutOther,
            exercise.comingBack,
          ],
        ),
        // The tutorial has one exercise.
        '_exercise.framing ?? _exercise.setupHint': <String>[
          seatedArmRaiseExercise.framing!,
        ],
        '_exercise.goingOut': <String>[seatedArmRaiseExercise.goingOut],
        '_exercise.comingBack': <String>[seatedArmRaiseExercise.comingBack],
      };
      final Set<String> said = <String>{
        ..._saidIn('motion_session_screen.dart'),
        ..._saidIn('motion_tutorial_screen.dart'),
      };
      expect(said, named.keys.toSet());
      for (final Iterable<String> sentences in named.values) {
        expect(lines, containsAll(sentences.toSet()));
      }
    });

    test('has a line for every prompt of the engine', () {
      final Set<ExerciseCueKind> covered = <ExerciseCueKind>{
        ExerciseCueKind.positive,
        for (final MotionExerciseDefinition exercise in measurableExercises)
          ...promptsOf(exercise),
      };
      expect(
        ExerciseCueKind.values.toSet().difference(covered),
        // It uses the line of the amplitude.
        <ExerciseCueKind>{ExerciseCueKind.tooSmall},
      );
      expect(lines, containsAll(FramingLines.all));
      expect(lines, contains(SessionLines.away));
      expect(lines, contains(SessionLines.tooSmall));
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
        speaker.speak('One.'),
      ]);
      expect(player.played, hasLength(1));
      expect(player.played.single, (await loadVoiceClips())['One.']);
    });

    test('says nothing after a stop or once it is disposed', () async {
      final Future<void> pending = speaker.speak('Your session has ended.');
      await speaker.stop();
      await pending;
      await speaker.dispose();
      await speaker.speak('One.');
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
