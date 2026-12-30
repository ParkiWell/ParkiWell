import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_cue_speaker.dart';

void main() {
  test('prefers an offline US English voice', () {
    final Map<String, String>? selected = selectOfflineEnglishVoice(<Object?>[
      <Object?, Object?>{
        'name': 'Online US',
        'locale': 'en-US',
        'network_required': '1',
      },
      <Object?, Object?>{
        'name': 'Local UK',
        'locale': 'en-GB',
        'network_required': '0',
      },
      <Object?, Object?>{
        'name': 'Local US',
        'locale': 'en-US',
        'network_required': '0',
      },
    ]);

    expect(selected, <String, String>{'locale': 'en-US', 'name': 'Local US'});
  });

  test('fails closed when only network voices are available', () {
    final Map<String, String>? selected = selectOfflineEnglishVoice(<Object?>[
      <Object?, Object?>{
        'name': 'Online US',
        'locale': 'en-US',
        'network_required': 'true',
      },
    ]);

    expect(selected, isNull);
  });

  test('prefers the most natural US English voice on iOS', () {
    Map<Object?, Object?> voice(
      String identifier, {
      String quality = 'default',
      String locale = 'en-US',
    }) => <Object?, Object?>{
      'name': identifier,
      'identifier': identifier,
      'locale': locale,
      'quality': quality,
    };
    final List<Object?> voices = <Object?>[
      voice('com.apple.speech.synthesis.voice.Fred'),
      voice('com.apple.eloquence.en-US.Eddy'),
      voice(
        'com.apple.voice.premium.en-GB.Kate',
        quality: 'premium',
        locale: 'en-GB',
      ),
      voice('com.apple.voice.compact.en-US.Samantha'),
      voice('com.apple.voice.enhanced.en-US.Ava', quality: 'enhanced'),
      voice('com.apple.voice.premium.en-US.Zoe', quality: 'premium'),
    ];
    String pick() => selectOfflineEnglishVoice(voices)!['identifier']!;

    expect(pick(), 'com.apple.voice.premium.en-US.Zoe');
    voices.removeLast();
    expect(pick(), 'com.apple.voice.enhanced.en-US.Ava');
    voices.removeLast();
    expect(pick(), 'com.apple.voice.compact.en-US.Samantha');
  });
}
