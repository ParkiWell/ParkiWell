import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/silk.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_view.dart';

/// One-time consent for camera-based motion measurement.
///
/// Every entry point that measures movement must pass this gate: single
/// exercises, guided routines, and videos the person chooses. All of them
/// process pictures the same way, so consent given on any one of them covers
/// the others.
/// The version in the key goes up when the coach starts to keep or send
/// something new, so people are asked again. Version 3 covers the recording
/// of single exercises.
const String motionCoachConsentKey = 'motion_coach_mediapipe_consent_v3';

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
    // Large text needs the room more than the picture does.
    final bool showsPicture =
        MediaQuery.textScalerOf(context).scale(10) < 14 &&
        MediaQuery.sizeOf(context).height > 640;
    return SafeArea(
      minimum: const EdgeInsets.only(bottom: 16),
      child: SizedBox(
        height: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.gutter,
                  16,
                  AppSpace.gutter,
                  16,
                ),
                children: <Widget>[
                  Stack(
                    children: <Widget>[
                      if (showsPicture)
                        const HeroSurface(
                          padding: EdgeInsets.all(14),
                          child: SizedBox(
                            height: 112,
                            width: double.infinity,
                            child: ExcludeSemantics(
                              child: MotionReferenceView(
                                exercise: seatedArmRaiseExercise,
                                preferFigure: true,
                              ),
                            ),
                          ),
                        ),
                      Padding(
                        padding: EdgeInsets.all(showsPicture ? 12 : 0),
                        child: GlassIconButton(
                          icon: AppIcons.close,
                          tooltip: 'Not now',
                          onPressed: () => Navigator.of(context).pop(false),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Semantics(
                    header: true,
                    child: Text(
                      'The coach watches how you move',
                      textScaler: MediaQuery.textScalerOf(
                        context,
                      ).clamp(maxScaleFactor: 1.5),
                      style: text.headlineLarge,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Motion coach offers general movement observations for '
                    'wellness.',
                    style: text.bodyMedium,
                  ),
                  const SizedBox(height: 22),
                  const _Fact(
                    icon: AppIcons.phone,
                    title: 'Pictures stay on this phone',
                    body:
                        'Camera images, videos, and body positions are '
                        'measured here. Single exercises are also recorded '
                        'here for your report.',
                  ),
                  const _Fact(
                    icon: AppIcons.cloud,
                    title: 'Scores can be backed up',
                    body:
                        'When you are signed in and result backup is on, '
                        'scores and repetition counts go to your account. '
                        'Motion coach settings control this.',
                  ),
                  const _Fact(
                    icon: AppIcons.trend,
                    title: 'Google may get usage numbers',
                    body:
                        'Google MediaPipe finds body positions on this phone. '
                        'It may receive performance and usage metrics about '
                        'that software.',
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.gutter,
                8,
                AppSpace.gutter,
                0,
              ),
              child: ModernButton(
                text: 'Continue',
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
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            icon,
            size: scaledIconSize(context, 26),
            color: context.colors.primary,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: text.titleMedium),
                const SizedBox(height: 4),
                Text(body, style: text.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
