import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'motion_voice_clips.dart';

abstract interface class MotionCueSpeaker {
  Future<void> initialize();

  /// Says [text] in place of anything it says now. Completes when the sentence
  /// has ended or something has replaced it.
  Future<void> speak(String text);

  Future<void> stop();

  Future<void> dispose();
}

/// Says the coach's sentences without a network connection.
///
/// Every sentence that the coach can say has a recording in
/// `assets/motion/voice`. The phone's own voice reads a sentence only when its
/// recording is missing or does not play.
///
/// Speech failure never interrupts pose analysis. Large text and haptics
/// remain available when neither voice works.
class PlatformMotionCueSpeaker implements MotionCueSpeaker {
  PlatformMotionCueSpeaker({FlutterTts? engine, MotionClipPlayer? clips})
    : _engine = engine ?? FlutterTts(),
      _player = clips ?? MotionClipPlayer();

  final FlutterTts _engine;
  final MotionClipPlayer _player;
  Map<String, String> _clips = const <String, String>{};
  Future<void>? _initialization;
  Future<bool>? _engineSetup;
  bool _engineSpoke = false;
  Completer<void>? _engineReplaced;
  bool _disposed = false;
  int _utteranceVersion = 0;

  @override
  Future<void> initialize() => _initialization ??= _loadClips();

  Future<void> _loadClips() async {
    if (kIsWeb) return;
    try {
      _clips = await loadVoiceClips();
      if (_clips.values.firstOrNull case final String asset) {
        unawaited(_player.warmUp(asset));
      }
    } catch (_) {
      // Without the list, the phone's own voice reads every sentence.
    }
  }

  @override
  Future<void> speak(String text) async {
    if (_disposed || kIsWeb || text.trim().isEmpty) return;
    final int version = ++_utteranceVersion;
    bool current() => !_disposed && version == _utteranceVersion;
    await _silence();
    await initialize();
    if (!current()) return;
    if (_clips[text] case final String asset) {
      try {
        await _player.play(asset);
        await _player.finished;
        return;
      } catch (_) {
        if (!current()) return;
      }
    }
    try {
      if (!await (_engineSetup ??= _setUpEngine()) || !current()) return;
      _engineSpoke = true;
      final Completer<void> replaced = _engineReplaced = Completer<void>();
      // Not every platform reports the end of a sentence that was stopped or
      // interrupted, and the coach must go on. A slow voice says about ten
      // characters in a second.
      await Future.any(<Future<void>>[
        Future<void>.value(_engine.speak(text)),
        replaced.future,
        Future<void>.delayed(Duration(seconds: 20 + text.length ~/ 10)),
      ]);
    } catch (_) {
      // Text and haptic cues remain available if speech is unavailable.
    }
  }

  /// Prepares the phone's own voice. Returns false when it has none that works
  /// offline.
  Future<bool> _setUpEngine() async {
    try {
      final Map<String, String>? voice = selectOfflineEnglishVoice(
        await _engine.getVoices,
      );
      if (voice == null) return false;
      await _engine.setLanguage('en-US');
      await _engine.setVoice(voice);
      // The plugin's normal rate is 0.5 on both platforms. Slower than 0.45,
      // the basic voices stretch vowels and become harder to follow.
      await _engine.setSpeechRate(0.45);
      await _engine.setVolume(1);
      await _engine.setPitch(1);
      await _engine.awaitSpeakCompletion(true);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _silence() async {
    _player.stop();
    if (!_engineSpoke) return;
    _engineSpoke = false;
    _engineReplaced?.complete();
    _engineReplaced = null;
    try {
      await _engine.stop();
    } catch (_) {
      // A stopped or unavailable platform engine needs no recovery.
    }
  }

  @override
  Future<void> stop() async {
    if (_disposed) return;
    ++_utteranceVersion;
    await _silence();
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _silence();
  }
}

/// Selects the most natural local English voice, preferring en-US.
///
/// Android marks network voices with `network_required=1`. Unknown voice
/// structures fail closed so speech cannot silently add a network dependency.
Map<String, String>? selectOfflineEnglishVoice(Object? rawVoices) {
  if (rawVoices is! List<Object?>) return null;
  Map<String, String>? best;
  int bestRank = -1;
  for (final Object? rawVoice in rawVoices) {
    if (rawVoice is! Map<Object?, Object?>) continue;
    final String networkRequired =
        rawVoice['network_required']?.toString().toLowerCase() ?? '0';
    if (networkRequired == '1' || networkRequired == 'true') continue;
    final String locale = rawVoice['locale']?.toString() ?? '';
    if (!locale.toLowerCase().startsWith('en')) continue;
    final String name = rawVoice['name']?.toString() ?? '';
    final String identifier = rawVoice['identifier']?.toString() ?? '';
    if (name.isEmpty && identifier.isEmpty) continue;
    final int rank =
        (locale.toLowerCase().startsWith('en-us') ? 100 : 0) +
        _naturalness(rawVoice['quality']?.toString() ?? '', identifier);
    if (rank <= bestRank) continue;
    bestRank = rank;
    best = <String, String>{
      'locale': locale,
      if (name.isNotEmpty) 'name': name,
      if (identifier.isNotEmpty) 'identifier': identifier,
    };
  }
  return best;
}

/// Ranks a voice from 0 to 4 by the quality its platform reports.
int _naturalness(String quality, String identifier) {
  // iOS lists its novelty voices and its old synthesizers next to the modern
  // ones, all as "default" quality. Only the identifier tells them apart.
  if (identifier.startsWith('com.apple.speech.synthesis.') ||
      identifier.startsWith('com.apple.eloquence.')) {
    return 0;
  }
  return switch (quality.toLowerCase()) {
    'premium' || 'very high' => 4,
    'enhanced' || 'high' => 3,
    'low' || 'very low' => 1,
    _ => 2,
  };
}
