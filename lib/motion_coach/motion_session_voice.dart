import 'dart:async';

import 'motion_coach_preferences.dart';
import 'motion_cue_speaker.dart';

/// Says what the person needs to hear, and nothing when speech is off.
class MotionSessionVoice {
  MotionSessionVoice({
    required MotionCueSpeaker speaker,
    required this.preferences,
  }) : _speaker = speaker;

  final MotionCueSpeaker _speaker;
  final MotionCoachPreferences preferences;
  Timer? _guidance;
  String? _saidGuidance;

  Future<void> initialize() => _speaker.initialize();

  void say(String text) {
    if (preferences.speechEnabled) unawaited(_speaker.speak(text));
  }

  void stop() => unawaited(_speaker.stop());

  /// Says what [read] returns once it has held for a moment, and leaves time
  /// to act on it before saying the next. Someone walking into place passes
  /// through several problems in a second. Call this on every change.
  void guide(String? Function() read) {
    if (read() == null) {
      forgetGuidance();
      return;
    }
    if (_guidance?.isActive ?? false) return;
    _guidance = Timer(const Duration(milliseconds: 700), () {
      final String? text = read();
      if (text == null || text == _saidGuidance) return;
      _saidGuidance = text;
      say(text);
      _guidance = Timer(const Duration(seconds: 3), () => guide(read));
    });
  }

  /// Treats the next problem as new, even when it is the same one.
  void forgetGuidance() {
    _guidance?.cancel();
    _guidance = null;
    _saidGuidance = null;
  }

  void dispose() {
    _guidance?.cancel();
    unawaited(_speaker.dispose());
  }
}
