import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import '../legal/legal_acceptance.dart';
import '../legal/legal_consent.dart' show AgreementBox, AgreementKey;
import '../legal/legal_document_screen.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_modal.dart';
import '../widgets/modern_button.dart';
import '../widgets/sheet_frame.dart';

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
  final AgreementKey _box = GlobalKey();

  /// Agreement to what Google receives. State health privacy laws ask for it
  /// apart from the agreement to use the camera.
  bool _google = false;

  void _continue() {
    if (!AgreementBox.allChecked({_box: _google})) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return SheetFrame.long(
      title: 'Before using Motion Coach',
      action: ModernButton(text: 'Agree and continue', onPressed: _continue),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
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
                "If you're signed in, they're also backed up to your "
                'account. This backup is on until you turn it off.',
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
          _Fact(
            icon: AppIcons.info,
            title: 'Technical data sent to Google',
            main:
                'Google does not receive images, video, or body '
                'positions. Motion Coach estimates your body position '
                'with Google MediaPipe, software that runs on your '
                'device.\n\n'
                'Google receives technical data about this software: how '
                'often and how fast it runs, its errors, the type of media it '
                'processes, the app that uses it, and the version of your '
                'operating system. The software may also contact Google for '
                'updates.\n\n'
                '${defaultTargetPlatform == TargetPlatform.android ? _androidData : ''}'
                'Google uses this data to measure performance and '
                'usage, to fix, maintain, and improve its software, '
                'and to detect misuse.',
          ),
          AgreementBox(
            key: _box,
            text:
                'I agree that Google receives this technical data, and '
                'no images or video, when I use Motion Coach.',
            isChecked: _google,
            onChanged: (bool value) => setState(() => _google = value),
          ),
          const SizedBox(height: AppSpace.s2),
          TextActionButton(
            text: 'Read the Privacy Policy',
            onPressed: () =>
                openLegalDocument(context, LegalDocumentType.privacyPolicy),
          ),
        ],
      ),
    );
  }
}

/// What the Android version of the software sends in addition. The privacy
/// policy lists the same data, so change both together.
const String _androidData =
    "Google also receives your device's manufacturer, model, and hardware "
    'details, the build of its system software, your language, country, and '
    'time zone, and your mobile network and type of connection.\n\n';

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
