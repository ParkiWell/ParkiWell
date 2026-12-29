import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';

/// One-time consent for camera-based motion measurement.
///
/// Every entry point that measures movement must pass this gate: single
/// exercises, guided routines, and videos the person chooses. All of them
/// process pictures the same way, so consent given on any one of them covers
/// the others.
/// The version in the key goes up when Motion Coach starts to keep or send
/// or say something new, so people are asked again.
const String motionCoachConsentKey = 'motion_coach_mediapipe_consent_v4';

Future<bool> ensureMotionCoachConsent(BuildContext context) async {
  final SharedPreferences preferences = await SharedPreferences.getInstance();
  if (preferences.getBool(motionCoachConsentKey) == true) return true;
  if (!context.mounted) return false;

  final bool? accepted = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 720),
    builder: (_) => const _ConsentSheet(),
  );
  if (accepted != true) return false;
  await preferences.setBool(motionCoachConsentKey, true);
  return true;
}

class _ConsentSheet extends StatelessWidget {
  const _ConsentSheet();

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return SafeArea(
      minimum: const EdgeInsets.only(bottom: 16),
      child: SizedBox(
        height: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpace.gutter),
                children: <Widget>[
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: GlassIconButton(
                      icon: AppIcons.close,
                      tooltip: 'Not now',
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                  ),
                  const SizedBox(height: AppSpace.s4),
                  Semantics(
                    header: true,
                    child: Text(
                      'Before using Motion Coach',
                      style: text.headlineMedium,
                    ),
                  ),
                  const SizedBox(height: AppSpace.s2),
                  Text(
                    'Motion Coach gives feedback on your exercises for '
                    'general wellness. It is not a medical assessment.',
                    style: text.bodyLarge,
                  ),
                  const SizedBox(height: AppSpace.s6),
                  const _Fact(
                    icon: AppIcons.camera,
                    title: 'Camera and recording',
                    body:
                        'The camera is used to estimate your body position '
                        'and count repetitions. Camera frames are processed '
                        'on your device and discarded.\n\n'
                        'A single exercise is also recorded on your device '
                        'for its report. The recording is deleted when you '
                        'close the report. Routines are not recorded.',
                  ),
                  const _Fact(
                    icon: AppIcons.trend,
                    title: 'Exercise results',
                    body:
                        'Movement scores, repetition counts, joint angles, '
                        'and timing are stored on your device. They are also '
                        'backed up to your account if you’re signed in and '
                        'result backup is on.',
                  ),
                  const _Fact(
                    icon: AppIcons.info,
                    title: 'Data sent to Google',
                    body:
                        'Google MediaPipe estimates your body position on '
                        'your device. Google receives technical data, such as '
                        'how often and how fast it runs, the app’s '
                        'identifier, and your system version. Google does not '
                        'receive images, video, or body positions.',
                  ),
                  const _Fact(
                    icon: AppIcons.document,
                    title: 'AI session summary',
                    body:
                        'This feature is off by default. If you turn it on, '
                        'the scores and repetition counts of a backed-up '
                        'session, and up to 10 earlier scores, are sent to '
                        'Anthropic, which writes a short summary. Your name, '
                        'images, and video are not sent.',
                  ),
                  Text(
                    'You can change result backup and AI summaries in Motion '
                    'Coach settings.',
                    style: text.bodyMedium,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.gutter,
                AppSpace.s2,
                AppSpace.gutter,
                0,
              ),
              child: ModernButton(
                text: 'Agree and continue',
                onPressed: () => Navigator.of(context).pop(true),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.s6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // Large text needs the width of the icon.
          if (!usesLargeText(context)) ...<Widget>[
            Icon(icon, size: 26, color: context.colors.primary),
            const SizedBox(width: AppSpace.s4),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Semantics(
                  header: true,
                  child: Text(title, style: text.titleMedium),
                ),
                const SizedBox(height: AppSpace.s1),
                Text(body, style: text.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
