import 'package:flutter/material.dart';

import '../singleton.dart';
import 'recovery_data.dart';
import 'recovery_library_screen.dart';

/// The library of speech videos: guided practice, and talks to learn from.
class SpeechScreen extends StatelessWidget {
  const SpeechScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final singleton = Singleton();
    return RecoveryLibraryScreen(
      kind: PracticeKind.speech,
      title: 'Speech videos',
      guideTitle: 'About speech videos',
      guideBody:
          'Guided sessions for voice strength, articulation, pace, and '
          'clarity. Use a comfortable voice, take breaks when you need them, '
          'and replay any section. When you finish a session, mark it as '
          'complete to add it to your history.',
      catalog: singleton.speeches,
      sessionCountForVideo: singleton.speechSessionCountForVideo,
    );
  }
}
