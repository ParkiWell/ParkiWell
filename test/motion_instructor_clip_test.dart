import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_instructor_clip.dart';
// The player is replaced below its public API, which has no fake of its own.
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeVideos videos;

  setUp(() => VideoPlayerPlatform.instance = videos = _FakeVideos());

  Future<void> show(
    WidgetTester tester,
    Widget clip, {
    bool reduceMotion = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: Scaffold(body: clip),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  const Widget clip = MotionInstructorClip(exercise: seatedArmRaiseExercise);

  testWidgets('plays without marks on the person, and pauses', (tester) async {
    await show(tester, const SingleChildScrollView(child: clip));
    expect(videos.isPlaying, isTrue);
    expect(
      find.text("The instructor uses weights. You don't need them."),
      findsOneWidget,
    );
    expect(find.text('Source: National Institute on Aging, NIH'), findsOne);
    await tester.tap(find.byTooltip('Pause the video'));
    await tester.pump();
    expect(videos.isPlaying, isFalse);
    await tester.tap(find.byTooltip('Play the video'));
    await tester.pump();
    expect(videos.isPlaying, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('mentions weights only where the instructor has some', (
    tester,
  ) async {
    await show(
      tester,
      const SingleChildScrollView(
        child: MotionInstructorClip(exercise: sitToStandExercise),
      ),
    );
    expect(find.textContaining('weights'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('waits for a tap with Reduce Motion', (tester) async {
    await show(
      tester,
      const SingleChildScrollView(child: clip),
      reduceMotion: true,
    );
    expect(videos.isPlaying, isFalse);
    await tester.tap(find.byTooltip('Play the video'));
    await tester.pump();
    expect(videos.isPlaying, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('stops while another page covers it or it has scrolled away', (
    tester,
  ) async {
    final ValueNotifier<bool> shown = ValueNotifier<bool>(true);
    final ScrollController scroll = ScrollController();
    addTearDown(shown.dispose);
    addTearDown(scroll.dispose);
    await show(
      tester,
      SingleChildScrollView(
        controller: scroll,
        child: Column(
          children: <Widget>[
            ValueListenableBuilder<bool>(
              valueListenable: shown,
              builder: (_, bool enabled, Widget? child) =>
                  TickerMode(enabled: enabled, child: child!),
              child: clip,
            ),
            const SizedBox(height: 3000),
          ],
        ),
      ),
    );
    expect(videos.isPlaying, isTrue);
    shown.value = false;
    await tester.pump();
    expect(videos.isPlaying, isFalse);
    shown.value = true;
    await tester.pump();
    expect(videos.isPlaying, isTrue);

    scroll.jumpTo(1500);
    await tester.pump();
    expect(videos.isPlaying, isFalse);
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
