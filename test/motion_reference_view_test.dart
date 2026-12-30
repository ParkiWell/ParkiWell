import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_reference_view.dart';
// The player is replaced below its public API, which has no fake of its own.
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final MotionReferenceLibrary library = MotionReferenceLibrary();
  late _FakeVideos videos;

  // Reading an asset needs real time, so the track is loaded before a test.
  setUpAll(() => library.loadClipTrack(seatedArmRaiseExercise));
  setUp(() => VideoPlayerPlatform.instance = videos = _FakeVideos());

  Future<int> updatesInOneSecond(WidgetTester tester, List<int> seen) async {
    seen.clear();
    for (int frame = 0; frame < 60; frame += 1) {
      await tester.pump(const Duration(microseconds: 16667));
    }
    return seen.length;
  }

  Widget clip(List<int> seen) => SizedBox(
    height: 200,
    child: MotionReferenceView(
      exercise: seatedArmRaiseExercise,
      library: library,
      onPosition: (_, _) => seen.add(1),
    ),
  );

  testWidgets(
    'moves the joints at the rate of the clip, and not when covered',
    (tester) async {
      final List<int> seen = <int>[];
      final ValueNotifier<bool> shown = ValueNotifier<bool>(true);
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: shown,
            builder: (_, bool enabled, Widget? child) =>
                TickerMode(enabled: enabled, child: child!),
            child: clip(seen),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(videos.isPlaying, isTrue);
      // The screen draws 60 frames and the clip has 30.
      expect(await updatesInOneSecond(tester, seen), lessThanOrEqualTo(31));
      expect(seen, isNotEmpty);
      // It does not ask the screen for a frame of its own.
      expect(tester.binding.transientCallbackCount, 0);

      shown.value = false;
      await tester.pump();
      await tester.pump();
      expect(videos.isPlaying, isFalse);
      expect(await updatesInOneSecond(tester, seen), 0);

      shown.value = true;
      await tester.pump();
      await tester.pump();
      expect(videos.isPlaying, isTrue);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('stops once it has scrolled away', (tester) async {
    final List<int> seen = <int>[];
    final ScrollController scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SingleChildScrollView(
          controller: scroll,
          child: Column(
            children: <Widget>[clip(seen), const SizedBox(height: 3000)],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(videos.isPlaying, isTrue);

    scroll.jumpTo(600);
    await tester.pump();
    await tester.pump();
    expect(videos.isPlaying, isFalse);
    expect(await updatesInOneSecond(tester, seen), 0);
    await tester.pumpWidget(const SizedBox());
  });
}

/// One clip that plays without a picture.
class _FakeVideos extends VideoPlayerPlatform {
  bool isPlaying = false;
  Duration _position = Duration.zero;

  @override
  Future<void> init() async {}

  @override
  Future<void> dispose(int playerId) async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async => 1;

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => Stream<VideoEvent>.value(
    VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(seconds: 12),
      size: const Size(648, 480),
      rotationCorrection: 0,
    ),
  ).asBroadcastStream();

  @override
  Future<void> play(int playerId) async => isPlaying = true;

  @override
  Future<void> pause(int playerId) async => isPlaying = false;

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  /// The player asks a few times a second while it plays.
  @override
  Future<Duration> getPosition(int playerId) async =>
      _position += const Duration(milliseconds: 100);

  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}
