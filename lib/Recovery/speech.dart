import 'package:flutter/material.dart';

import '../singleton.dart';
import 'recovery_data.dart';
import 'recovery_library_screen.dart';

/// The library of speech sessions.
class SpeechScreen extends StatelessWidget {
  const SpeechScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final singleton = Singleton();
    return RecoveryLibraryScreen(
      kind: PracticeKind.speech,
      title: 'Speech sessions',
      description: 'Voice strength, articulation, pace, and clarity.',
      guideTitle: 'Speech practice guide',
      guideBody:
          'Practice in a comfortable voice, pause when you need to, and '
          'repeat sections at your own pace. When you finish, mark the '
          'session as finished once.',
      catalog: singleton.speeches,
      sessionCountForVideo: singleton.speechSessionCountForVideo,
    );
  }
}
