import 'dart:async';

import 'motion_coach_preferences.dart';
import 'motion_cue_speaker.dart';

/// Says what the person needs to hear, and nothing when speech is off.
class MotionSessionVoice {
  MotionSessionVoice({
    required MotionCueSpeaker speaker,
    required this.preferences,
    this.onQuiet,
  }) : _speaker = speaker;

  final MotionCueSpeaker _speaker;
  final MotionCoachPreferences preferences;

  /// Called when a sentence has ended and no other one follows.
  final void Function()? onQuiet;
  Timer? _guidance;
  String? _saidGuidance;
  int _sentence = 0;
  bool _isSpeaking = false;
  String? _next;
  Timer? _patience;

  /// True from the start of a sentence until its end.
  bool get isSpeaking => _isSpeaking;

  Future<void> initialize() => _speaker.initialize();

  /// Says [text] now, in place of the sentence in progress.
  void say(String text) {
    _forgetNext();
    if (preferences.speechEnabled) unawaited(_speak(text));
  }

  /// Says [text] once the sentence in progress has ended, so neither is cut
  /// off. Only the newest one waits. It is dropped after [patience], because
  /// late advice would be about an earlier movement.
  void sayNext(String text, {Duration patience = const Duration(seconds: 3)}) {
    if (!_isSpeaking) {
      say(text);
      return;
    }
    _forgetNext();
    _next = text;
    _patience = Timer(patience, () => _next = null);
  }

  void _forgetNext() {
    _patience?.cancel();
    _next = null;
  }

  Future<void> _speak(String text) async {
    final int sentence = ++_sentence;
    _isSpeaking = true;
    await _speaker.speak(text);
    if (sentence != _sentence) return;
    _isSpeaking = false;
    if (_next case final String next) {
      say(next);
    } else {
      onQuiet?.call();
    }
  }

  void stop() {
    ++_sentence;
    _isSpeaking = false;
    _forgetNext();
    unawaited(_speaker.stop());
  }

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
      if (_isSpeaking) {
        // Counting waits until the problem is solved, so the person has to
        // hear about it, however long the sentence in progress is.
        _guidance = null;
        guide(read);
        return;
      }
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
    ++_sentence;
    _forgetNext();
    unawaited(_speaker.dispose());
  }
}
