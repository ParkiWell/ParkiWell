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

  /// The problem that has to last before it is said.
  String? _candidate;
  int _sentence = 0;
  bool _isSpeaking = false;

  /// What to say after the sentence in progress, the first one first.
  final List<_Line> _waiting = <_Line>[];

  /// More sentences than this would leave no quiet between two repetitions.
  static const int _mostWaiting = 3;

  /// True from the start of a sentence until its end.
  bool get isSpeaking => _isSpeaking;

  Future<void> initialize() => _speaker.initialize();

  /// Says [text] now, in place of the sentence in progress.
  void say(String text) {
    _forgetWaiting();
    if (preferences.speechEnabled) unawaited(_speak(text));
  }

  /// Says [text] once everything before it has been said, so no sentence cuts
  /// another one off. It is dropped after [patience], because late advice would
  /// be about an earlier movement.
  void sayNext(String text, {Duration patience = const Duration(seconds: 3)}) {
    if (!_isSpeaking) {
      say(text);
      return;
    }
    if (_waiting.length == _mostWaiting) _waiting.removeAt(0).patience.cancel();
    late final _Line line;
    line = _Line(text, Timer(patience, () => _waiting.remove(line)));
    _waiting.add(line);
  }

  Future<void> _speak(String text) async {
    final int sentence = ++_sentence;
    _isSpeaking = true;
    await _speaker.speak(text);
    if (sentence != _sentence) return;
    _isSpeaking = false;
    if (_waiting.isEmpty) {
      onQuiet?.call();
      return;
    }
    final _Line line = _waiting.removeAt(0);
    line.patience.cancel();
    unawaited(_speak(line.text));
  }

  void _forgetWaiting() {
    for (final _Line line in _waiting) {
      line.patience.cancel();
    }
    _waiting.clear();
  }

  void stop() {
    ++_sentence;
    _isSpeaking = false;
    _forgetWaiting();
    unawaited(_speaker.stop());
  }

  /// Says what [read] returns once it has held for [after], and leaves time
  /// to act on it before saying the next. Someone walking into place passes
  /// through several problems in a second. Call this on every change.
  void guide(
    String? Function() read, {
    Duration after = const Duration(milliseconds: 700),
  }) {
    final String? text = read();
    if (text == null) {
      forgetGuidance();
      return;
    }
    if (_guidance?.isActive ?? false) {
      // The time to act on the last one runs on. A new problem begins anew.
      if (_candidate == null || _candidate == text) return;
      _guidance!.cancel();
    }
    _candidate = text;
    _guidance = Timer(after, () {
      _candidate = null;
      if (text == _saidGuidance) return;
      if (_isSpeaking || text != read()) {
        // Counting waits until the problem is solved, so the person has to
        // hear about it, however long the sentence in progress is.
        guide(read, after: after);
        return;
      }
      _saidGuidance = text;
      say(text);
      _guidance = Timer(
        const Duration(seconds: 3),
        () => guide(read, after: after),
      );
    });
  }

  /// Treats the next problem as new, even when it is the same one.
  void forgetGuidance() {
    _guidance?.cancel();
    _guidance = null;
    _saidGuidance = null;
    _candidate = null;
  }

  void dispose() {
    _guidance?.cancel();
    ++_sentence;
    _forgetWaiting();
    unawaited(_speaker.dispose());
  }
}

/// A sentence that waits for its turn, and the time it may wait.
class _Line {
  const _Line(this.text, this.patience);

  final String text;
  final Timer patience;
}
