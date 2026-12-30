import 'package:flutter/material.dart';

import '../legal/legal_acceptance.dart';
import '../legal/legal_consent.dart' show AgreementBox;
import '../legal/legal_document_screen.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';

/// One-time consent for camera-based motion measurement.
///
/// Every entry point that measures movement must pass this gate: single
/// exercises, guided routines, and videos the person chooses. All of them
/// process pictures the same way, so consent given on any one of them covers
/// the others. The Motion Coach settings withdraw it.
Future<bool> ensureMotionCoachConsent(BuildContext context) async {
  final LegalAcceptance acceptance = LegalAcceptance.shared;
  if (acceptance.has(LegalConsent.motionCoach)) return true;

  final bool? accepted = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 720),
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
      minimum: const EdgeInsets.only(bottom: 16),
      child: SizedBox(
        height: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpace.gutter),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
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
                          'Your device uses camera frames to follow your '
                          'movement, and then discards them. A single exercise '
                          'is also recorded for its report. The recording is '
                          'deleted when you close the report. Routines are not '
                          'recorded.',
                    ),
                    const _Fact(
                      icon: AppIcons.trend,
                      title: 'Motion Coach results',
                      body:
                          'Scores, repetition counts, joint angles, timing, '
                          'and written feedback are stored on your device. '
                          "They are also backed up to your account if you're "
                          'signed in and result backup is on.',
                    ),
                    // The agreement below is about this fact, so all of it
                    // stays in view.
                    const _Fact(
                      icon: AppIcons.info,
                      title: 'Data sent to Google',
                      body:
                          'Google MediaPipe estimates your body position on '
                          'your device. Google receives technical data: how '
                          "often and how fast it runs, the app's identifier, "
                          'and your system version. The software may also '
                          'contact Google for updates.\n\n'
                          'Google uses this data to measure performance and '
                          'usage, to fix, maintain, and improve its software, '
                          'and to detect misuse. Google does not receive '
                          'images, video, or body positions.',
                    ),
                    Text(
                      'AI session summaries are off by default and ask for '
                      'your permission separately. You can withdraw this '
                      'consent and change result backup in Settings under '
                      'Motion Coach.',
                      style: text.bodyMedium,
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextActionButton(
                        text: 'Read the Privacy Policy',
                        onPressed: () => openLegalDocument(
                          context,
                          LegalDocumentType.privacyPolicy,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpace.s4),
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
                  ],
                ),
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
