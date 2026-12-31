import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/motion_coach/motion_session_voice.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'motion_session_fakes.dart';

void main() {
  late FakeCueSpeaker speaker;
  late MotionSessionVoice voice;
  late int quiet;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    speaker = FakeCueSpeaker()..length = const Duration(seconds: 2);
    quiet = 0;
    voice = MotionSessionVoice(
      speaker: speaker,
      preferences: MotionCoachPreferences(),
      onQuiet: () => quiet += 1,
    );
  });

  testWidgets('says one sentence after the other', (tester) async {
    voice
      ..say('Begin.')
      ..sayNext('Two.', patience: const Duration(seconds: 3))
      ..sayNext('Advice.', patience: const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(speaker.spoken, <String>['Begin.']);
    expect(voice.isSpeaking, isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(speaker.spoken, <String>['Begin.', 'Two.']);
    await tester.pump(const Duration(seconds: 2));
    expect(speaker.spoken, <String>['Begin.', 'Two.', 'Advice.']);
    expect(quiet, 0);
    await tester.pump(const Duration(seconds: 2));
    expect(quiet, 1);
    expect(voice.isSpeaking, isFalse);
  });

  testWidgets('keeps the newest three when many wait', (tester) async {
    voice.say('Begin.');
    for (final String line in <String>['A.', 'B.', 'C.', 'D.']) {
      voice.sayNext(line, patience: const Duration(seconds: 20));
    }
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    expect(speaker.spoken, <String>['Begin.', 'B.', 'C.', 'D.']);
  });

  testWidgets('says a problem only after it has lasted', (tester) async {
    String? problem = 'Come a little closer';
    void read() =>
        voice.guide(() => problem, after: const Duration(seconds: 4));
    read();
    await tester.pump(const Duration(seconds: 3));
    problem = 'Stay in the middle';
    read();
    await tester.pump(const Duration(seconds: 3));
    expect(speaker.spoken, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(speaker.spoken, <String>['Stay in the middle']);
    problem = null;
    read();
    await tester.pump(const Duration(seconds: 9));
    expect(speaker.spoken, hasLength(1));
  });

  testWidgets('drops advice that waited too long', (tester) async {
    voice
      ..say('Begin.')
      ..sayNext('Late.', patience: const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 2));
    expect(speaker.spoken, <String>['Begin.']);
    expect(quiet, 1);
  });

  testWidgets('says urgent things at once', (tester) async {
    voice
      ..say('Begin.')
      ..sayNext('Advice.')
      ..say('Your session has ended.');
    await tester.pump(const Duration(seconds: 4));
    expect(speaker.spoken, <String>['Begin.', 'Your session has ended.']);
    expect(quiet, 1);
  });

  testWidgets('forgets what waits when it stops', (tester) async {
    voice
      ..say('Begin.')
      ..sayNext('Advice.')
      ..stop();
    expect(voice.isSpeaking, isFalse);
    await tester.pump(const Duration(seconds: 4));
    expect(speaker.spoken, <String>['Begin.']);
    expect(quiet, 0);
  });

  testWidgets('keeps guidance until the sentence in progress ends', (
    tester,
  ) async {
    speaker.length = const Duration(seconds: 7);
    voice
      ..say('Begin.')
      ..guide(() => 'Move back into the picture');
    await tester.pump(const Duration(seconds: 6));
    expect(speaker.spoken, <String>['Begin.']);
    await tester.pump(const Duration(seconds: 2));
    expect(speaker.spoken, <String>['Begin.', 'Move back into the picture']);
    await tester.pump(const Duration(seconds: 12));
    expect(speaker.spoken, hasLength(2));
    voice.forgetGuidance();
  });
}
