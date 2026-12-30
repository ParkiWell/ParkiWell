import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../legal/legal_document.dart' show legalContactEmail;
import '../legal/legal_document_screen.dart';
import '../services/tutorial_service.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/parkiwell_mark.dart';
import 'settings_widgets.dart';

/// The tour, the legal documents, and the version.
class HelpPage extends StatefulWidget {
  const HelpPage({super.key});

  @override
  State<HelpPage> createState() => _HelpPageState();
}

class _HelpPageState extends State<HelpPage> {
  String? _version;

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() => _version = '${info.version} (${info.buildNumber})');
    } catch (_) {
      // Without a version the line shows the name alone.
    }
  }

  Future<void> _replayTour() async {
    final navigator = Navigator.of(context);
    final tour = TutorialService();
    await tour.resetTutorial();
    Singleton().setPage(AppTab.home);
    // The overlay around the shell restarts the tour in place, so only the
    // routes above the shell need to go.
    navigator.popUntil((route) => route.isFirst);
    tour.requestRestart();
  }

  Future<void> _contact() async {
    final messenger = ScaffoldMessenger.of(context);
    final opened = await launchUrl(
      Uri(scheme: 'mailto', path: legalContactEmail),
    ).catchError((Object _) => false);
    // A device without a mail app still needs the address.
    if (!opened) {
      showAppMessageOn(messenger, 'Email us at $legalContactEmail.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return AppPage(
      title: 'Help and about',
      body: SettingsScroll(
        children: [
          GroupedSection(
            children: [
              ValueRow(title: 'Replay the tour', onTap: _replayTour),
              ValueRow(
                title: 'Contact us',
                subtitle: 'Questions, reports, and privacy requests',
                onTap: _contact,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.section),
          GroupedSection(
            header: 'Terms and privacy',
            children: [
              for (final type in LegalDocumentType.values)
                ValueRow(
                  title: switch (type) {
                    LegalDocumentType.washingtonHealthData =>
                      'Washington health data privacy',
                    LegalDocumentType.nevadaHealthData =>
                      'Nevada health data privacy',
                    _ => type.title,
                  },
                  onTap: () => openLegalDocument(context, type),
                ),
            ],
          ),
          const SizedBox(height: AppSpace.s6),
          const SettingsText(
            'ParkiWell helps you track your health and practice exercises. It '
            'does not provide medical advice. Talk with your care team before '
            'you change your treatment.',
          ),
          const SizedBox(height: AppSpace.s12),
          Center(child: ParkiWellMark(size: 56, color: colors.primary)),
          const SizedBox(height: AppSpace.s2),
          Text(
            _version == null ? 'ParkiWell' : 'ParkiWell $_version',
            textAlign: TextAlign.center,
            style: textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}
