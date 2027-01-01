import 'package:flutter/material.dart';

import 'exerciseVideo.dart';
import 'recovery_data.dart';
import 'speechAudio.dart';

/// Opens the page of [session], where its video waits for a tap.
Future<void> openGuidedSession(BuildContext context, GuidedSession session) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => session.kind == PracticeKind.speech
            ? SpeechAudio(videoId: session.videoId)
            : ExerciseVideo(videoId: session.videoId),
      ),
    );
