import 'dart:async';

import 'package:flutter/material.dart';

import '../motion_coach/motion_coach_practice.dart';
import '../motion_coach/motion_coach_preferences.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart';
import 'settings_widgets.dart';

/// How the motion coach gives feedback, and what it shares.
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
      title: 'Motion coach',
      body: ListenableBuilder(
        listenable: _preferences,
        builder: (context, _) {
          final p = _preferences;
          final loaded = p.isLoaded;
          return SettingsScroll(
            children: [
              const SettingsLead(
                title: 'How your coach talks to you',
                body: 'Cues always appear on screen in large text.',
              ),
              const SizedBox(height: 28),
              GroupedSection(
                children: [
                  SwitchRow(
                    title: 'Spoken cues',
                    subtitle: 'Hear a short cue as you move',
                    value: p.speechEnabled,
                    onChanged: loaded ? p.setSpeechEnabled : null,
                  ),
                  SwitchRow(
                    title: 'Vibrate on each count',
                    subtitle: 'Feel every movement that is counted',
                    value: p.hapticsEnabled,
                    onChanged: loaded ? p.setHapticsEnabled : null,
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.section),
              GroupedSection(
                children: [
                  GroupedRow(
                    title: 'Practice without the camera',
                    subtitle: 'Learn the ring, the guide, and corrections',
                    onTap: () => unawaited(openMotionPractice(context)),
                  ),
                ],
              ),
              // Both choices below need an account, so a guest has nothing
              // to decide here.
              if (!Singleton().isGuest) ...[
                const SizedBox(height: AppSpace.section),
                GroupedSection(
                  header: 'Your results',
                  footer: 'Camera images never leave this phone.',
                  children: [
                    SwitchRow(
                      title: 'Back up results',
                      subtitle: 'Scores and movement counts only',
                      value: p.syncResultsEnabled,
                      onChanged: loaded ? p.setSyncResultsEnabled : null,
                    ),
                    SwitchRow(
                      title: 'AI session summary',
                      subtitle: p.syncResultsEnabled
                          ? 'Sends your session scores to an AI service, '
                                'which writes a short summary'
                          : 'Needs results backup',
                      value: p.syncResultsEnabled && p.aiSummaryEnabled,
                      onChanged: loaded && p.syncResultsEnabled
                          ? p.setAiSummaryEnabled
                          : null,
                    ),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
