import 'dart:async';

import 'package:flutter/material.dart';

import '../legal/legal_acceptance.dart';
import '../motion_coach/motion_coach_preferences.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import 'settings_widgets.dart';

/// What happens to the camera data, for guests and members alike.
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
            'ParkiWell uses an AI service from a company called Anthropic to '
            'write a short summary when you finish a routine or open an '
            'earlier result.',
        details: const [
          DialogList('Sent for each summary:', [
            'Your match scores, with the previous one for the same routine',
            'Your scores for range of motion, pace, smoothness, and left and '
                'right sides in each exercise',
            'The number of exercises, how many were measured, and your '
                'planned and completed repetitions',
            "The fact that ParkiWell is an app for people with Parkinson's "
                'disease',
          ]),
          DialogList('Not sent:', [
            'Your name, email address, images, and video',
          ]),
          Text(
            'Each summary is stored with its result in your account. Anthropic '
            'can keep the data that it receives for a limited time.\n\n'
            'You can turn this off here at any time. That does not delete '
            'earlier summaries. AI can make mistakes, and a summary is not '
            'medical advice.',
          ),
        ],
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
                    "You'll always see instructions and feedback on screen, "
                    'too.',
                children: [
                  SwitchRow(
                    title: 'Spoken feedback',
                    subtitle: 'Hear instructions and feedback as you exercise.',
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
                header: 'Starting an exercise',
                children: [
                  SwitchRow(
                    title: 'Start automatically',
                    subtitle:
                        "Exercises start 10 seconds after you're in position. "
                        'When this is off, raise one hand or tap Start to '
                        'begin.',
                    value: p.startsAutomatically,
                    onChanged: loaded ? p.setStartsAutomatically : null,
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.section),
              // Backup and the summary need an account, so a guest has
              // nothing to decide here.
              if (!guest) ...[
                GroupedSection(
                  header: 'Results',
                  footer:
                      'Even when result backup is off, the name and time of '
                      'each exercise are backed up with your practice history. '
                      "Turning it off doesn't delete results already in your "
                      'account.',
                  children: [
                    SwitchRow(
                      title: 'Back up Motion Coach results',
                      subtitle:
                          'Stores your scores, repetition counts, joint '
                          'angles, timing, feedback, and other details of each '
                          'exercise in your account.',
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
                const SizedBox(height: AppSpace.section),
              ],
              const GroupedSection(
                header: 'Camera and privacy',
                children: [
                  GroupedRow(
                    title: 'Stays on this device',
                    subtitle:
                        'Camera images, video, and body positions. They are '
                        'never uploaded.',
                  ),
                  GroupedRow(
                    title: 'Sent to Google',
                    subtitle:
                        'Performance, usage, and device data from Google '
                        'MediaPipe, the software that estimates body position.',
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
                          "Motion Coach won't use the camera until you agree "
                          'again.',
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
