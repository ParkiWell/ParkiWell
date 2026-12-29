import 'dart:async';

import 'package:flutter/material.dart';

import '../motion_coach/motion_coach_practice.dart';
import '../motion_coach/motion_coach_preferences.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart';
import 'settings_widgets.dart';

/// What happens to the camera data, for guests and members alike.
const String _cameraFacts =
    'Camera images, video, and body positions are processed on this device '
    'and are never uploaded. Google MediaPipe, the software that estimates '
    'body position, sends performance and usage data to Google.';

/// How Motion Coach gives feedback, and what it shares.
class CoachingPage extends StatefulWidget {
  const CoachingPage({super.key});

  @override
  State<CoachingPage> createState() => _CoachingPageState();
}

class _CoachingPageState extends State<CoachingPage> {
  final _preferences = MotionCoachPreferences.shared;

  @override
  void initState() {
    super.initState();
    if (!_preferences.isLoaded) unawaited(_preferences.load());
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'Motion Coach',
      body: ListenableBuilder(
        listenable: _preferences,
        builder: (context, _) {
          final p = _preferences;
          final loaded = p.isLoaded;
          final guest = Singleton().isGuest;
          return SettingsScroll(
            children: [
              GroupedSection(
                header: 'Coaching and feedback',
                footer:
                    'Instructions and feedback always appear on screen as '
                    'well.',
                children: [
                  SwitchRow(
                    title: 'Spoken feedback',
                    subtitle: 'Hear instructions and feedback as you exercise.',
                    value: p.speechEnabled,
                    onChanged: loaded ? p.setSpeechEnabled : null,
                  ),
                  SwitchRow(
                    title: 'Vibrate after each repetition',
                    subtitle: 'Feel a vibration when a repetition is counted.',
                    value: p.hapticsEnabled,
                    onChanged: loaded ? p.setHapticsEnabled : null,
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.section),
              GroupedSection(
                header: 'Tutorial',
                children: [
                  ValueRow(
                    title: 'Practice without the camera',
                    subtitle:
                        'Learn how to follow the guide and read your feedback.',
                    onTap: () => unawaited(openMotionPractice(context)),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.section),
              // Backup and the summary need an account, so a guest has
              // nothing to decide here and reads only what happens to the
              // camera data.
              if (guest) ...[
                const SettingsHeading('Camera and privacy'),
                const SizedBox(height: AppSpace.heading),
                const SettingsText(_cameraFacts),
              ] else
                GroupedSection(
                  header: 'Results and privacy',
                  footer: _cameraFacts,
                  children: [
                    SwitchRow(
                      title: 'Back up exercise results',
                      subtitle:
                          'Save movement scores and repetition counts to '
                          'your account.',
                      value: p.syncResultsEnabled,
                      onChanged: loaded ? p.setSyncResultsEnabled : null,
                    ),
                    SwitchRow(
                      title: 'AI session summaries',
                      subtitle:
                          'Send the scores and repetition counts of a session '
                          'to Anthropic, an AI company, to generate a short '
                          'written summary. Your name, images, and video are '
                          'never sent.'
                          '${p.syncResultsEnabled ? '' : ' To use this, turn '
                                    'on Back up exercise results.'}',
                      value: p.syncResultsEnabled && p.aiSummaryEnabled,
                      onChanged: loaded && p.syncResultsEnabled
                          ? p.setAiSummaryEnabled
                          : null,
                    ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}
