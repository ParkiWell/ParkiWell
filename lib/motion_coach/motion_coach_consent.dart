import 'package:flutter/material.dart';

import '../legal/legal_acceptance.dart';
import '../legal/legal_consent.dart' show AgreementBox;
import '../legal/legal_document_screen.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_modal.dart';
import '../widgets/liquid_glass.dart' show ActionDock;
import '../widgets/modern_button.dart';
import '../widgets/sheet_frame.dart' show SheetTitle;

/// One-time consent for camera-based motion measurement.
///
/// Every entry point that measures movement must pass this gate: single
/// exercises, guided routines, and videos the person chooses. All of them
/// process pictures the same way, so consent given on any one of them covers
/// the others. The Motion Coach settings withdraw it.
Future<bool> ensureMotionCoachConsent(BuildContext context) async {
  final LegalAcceptance acceptance = LegalAcceptance.shared;
  if (acceptance.has(LegalConsent.motionCoach)) return true;

  final bool? accepted = await showAppSheet<bool>(
    context: context,
    builder: (_) => const _ConsentSheet(),
  );
  if (accepted != true) return false;
  await acceptance.give(LegalConsent.motionCoach);
  Singleton().saveConsentRecord();
  return true;
}

class _ConsentSheet extends StatefulWidget {
  const _ConsentSheet();

  @override
  State<_ConsentSheet> createState() => _ConsentSheetState();
}

class _ConsentSheetState extends State<_ConsentSheet> {
  final GlobalKey _boxKey = GlobalKey();

  /// Agreement to what Google receives. State health privacy laws ask for it
  /// apart from the agreement to use the camera.
  bool _google = false;
  bool _showError = false;

  void _continue() {
    if (_google) {
      Navigator.of(context).pop(true);
      return;
    }
    HapticUtils.error();
    setState(() => _showError = true);
    // The box is below the facts and can be out of view.
    final BuildContext? box = _boxKey.currentContext;
    if (box != null) {
      Scrollable.ensureVisible(
        box,
        alignment: 0.5,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 260),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return SafeArea(
      bottom: false,
      child: SizedBox(
        height: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.gutter,
                  AppSpace.gutter,
                  AppSpace.gutter,
                  AppSpace.s6,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const SheetTitle('Before using Motion Coach'),
                    const SizedBox(height: AppSpace.s3),
                    WholeWordText(
                      'Motion Coach gives feedback on your exercises for '
                      'general wellness. It is not a medical assessment.',
                      style: text.bodyLarge,
                    ),
                    const SizedBox(height: AppSpace.s6),
                    const _Fact(
                      icon: AppIcons.camera,
                      title: 'Camera and recording',
                      main:
                          'Motion Coach processes camera images on your device '
                          'to follow your movements, then discards them.',
                      more:
                          'When you do a single exercise, it also records a '
                          'temporary video for your report and deletes the '
                          'video when you close the report. No video is '
                          'recorded during routines.',
                    ),
                    const _Fact(
                      icon: AppIcons.trend,
                      title: 'Motion Coach results',
                      main:
                          'Scores, repetition counts, joint angles, timing, '
                          'and written feedback are stored on your device.',
                      more:
                          "If you're signed in and result backup is on, "
                          "they're also backed up to your account.",
                    ),
                    const _Fact(
                      icon: AppIcons.settings,
                      title: 'Your choices',
                      main:
                          'AI-generated summaries are off by default. If you '
                          "choose to turn them on, we'll ask for your "
                          'permission separately.',
                      more:
                          'You can withdraw this consent and change result '
                          'backup in Profile, under Motion Coach.',
                    ),
                    // The agreement is about this fact, so it follows directly
                    // and all of the text has the same weight.
                    const _Fact(
                      icon: AppIcons.info,
                      title: 'Technical data for Google',
                      main:
                          'Google does not receive images, video, or body '
                          'positions. Its software, Google MediaPipe, '
                          'estimates your body position on your device.\n\n'
                          'Google receives technical data about this software: '
                          "how often and how fast it runs, the app's "
                          'identifier, and your system version. The software '
                          'may also contact Google for updates.\n\n'
                          'Google uses this data to measure performance and '
                          'usage, to fix, maintain, and improve its software, '
                          'and to detect misuse.',
                    ),
                    AgreementBox(
                      key: _boxKey,
                      text:
                          'I agree that Google receives this technical data '
                          'when I use Motion Coach.',
                      isChecked: _google,
                      onChanged: (bool value) =>
                          setState(() => _google = value),
                      error: _showError && !_google
                          ? 'Check the box to continue.'
                          : null,
                    ),
                    const SizedBox(height: AppSpace.s2),
                    TextActionButton(
                      text: 'Read the Privacy Policy',
                      onPressed: () => openLegalDocument(
                        context,
                        LegalDocumentType.privacyPolicy,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            ActionDock(
              ground: context.colors.surfaceSheet,
              child: ModernButton(
                text: 'Agree and continue',
                onPressed: _continue,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({
    required this.icon,
    required this.title,
    required this.main,
    this.more,
  });

  final IconData icon;
  final String title;

  /// What someone has to know. The rest of the fact is in [more].
  final String main;
  final String? more;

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
                WholeWordText(
                  main,
                  style: text.bodyMedium?.copyWith(
                    color: context.colors.textPrimary,
                  ),
                ),
                if (more case final String more) ...<Widget>[
                  const SizedBox(height: AppSpace.s1),
                  WholeWordText(more, style: text.bodyMedium),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
