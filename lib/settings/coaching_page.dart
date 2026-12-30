import 'dart:async';

import 'package:flutter/material.dart';

import '../legal/legal_acceptance.dart';
import '../motion_coach/motion_tutorial_launcher.dart';
import '../motion_coach/motion_coach_preferences.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../widgets/app_feedback.dart';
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

  /// Turning the summary on sends data to an AI company, so it needs a
  /// clear answer of its own. Turning it off takes one tap.
  Future<void> _setAiSummary(bool isOn) async {
    if (isOn) {
      final agreed = await showChoiceDialog<bool>(
        context,
        title: 'Send results to Anthropic?',
        message:
            'Anthropic is an AI company. It writes a short summary when you '
            'finish a routine or open an earlier result.\n\n'
            'For each summary, ParkiWell sends the scores, the number of '
            'exercises and repetitions, your previous score for the same '
            'routine, and the fact that ParkiWell is an app for people with '
            "Parkinson's disease. Your name, images, and video are not "
            'sent.\n\n'
            'AI can make mistakes, and the summary is not medical advice. You '
            'can turn this off here at any time.',
        primary: const DialogChoice('Allow', true),
        cancelLabel: "Don't allow",
      );
      if (agreed != true) return;
    }
    await _preferences.setAiSummaryEnabled(isOn);
    Singleton().saveConsentRecord();
  }

  Future<void> _withdrawConsent() async {
    final messenger = ScaffoldMessenger.of(context);
    await LegalAcceptance.shared.withdraw(LegalConsent.motionCoach);
    Singleton().saveConsentRecord();
    showAppMessageOn(
      messenger,
      "Consent withdrawn. Motion Coach won't use the camera until you agree "
      'again. Your earlier results are unchanged.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'Motion Coach',
      body: ListenableBuilder(
        listenable: Listenable.merge([_preferences, LegalAcceptance.shared]),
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
                    subtitle:
                        'Read instructions and feedback aloud as you exercise.',
                    value: p.speechEnabled,
                    onChanged: loaded ? p.setSpeechEnabled : null,
                  ),
                  SwitchRow(
                    title: 'Vibrate after each repetition',
                    value: p.hapticsEnabled,
                    onChanged: loaded ? p.setHapticsEnabled : null,
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.section),
              GroupedSection(
                children: [
                  ValueRow(
                    title: 'Motion Coach tutorial',
                    subtitle:
                        'Learn how to follow the guide and read your feedback.',
                    onTap: () => unawaited(openMotionTutorial(context)),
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
                      title: 'Back up Motion Coach results',
                      subtitle:
                          'Save scores, repetition counts, joint angles, '
                          'timing, and feedback to your account. The name and '
                          'time of each exercise are backed up with your '
                          'practice history even when this is off. Turning it '
                          "off doesn't delete results already in your account.",
                      value: p.syncResultsEnabled,
                      onChanged: loaded ? p.setSyncResultsEnabled : null,
                    ),
                    SwitchRow(
                      title: 'AI session summaries',
                      subtitle:
                          'Get a short summary written by AI after a routine.'
                          '${p.syncResultsEnabled ? '' : ' To use this, turn '
                                    'on Back up Motion Coach results.'}',
                      value: p.syncResultsEnabled && p.aiSummaryEnabled,
                      onChanged: loaded && p.syncResultsEnabled
                          ? _setAiSummary
                          : null,
                    ),
                  ],
                ),
              if (LegalAcceptance.shared.has(LegalConsent.motionCoach)) ...[
                const SizedBox(height: AppSpace.section),
                GroupedSection(
                  header: 'Consent',
                  children: [
                    ValueRow(
                      title: 'Withdraw Motion Coach consent',
                      subtitle:
                          'Motion Coach stops using the camera until you '
                          'agree again.',
                      onTap: _withdrawConsent,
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
