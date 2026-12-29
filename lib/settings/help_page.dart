import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../legal/legal_document_screen.dart';
import '../services/tutorial_service.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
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
    Singleton().setPage(0);
    // The overlay around the shell restarts the tour in place, so only the
    // routes above the shell need to go.
    navigator.popUntil((route) => route.isFirst);
    tour.requestRestart();
  }

  void _openDocument(LegalDocumentType type) =>
      openSettingsPage<void>(context, LegalDocumentScreen(type: type));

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
                title: 'Terms of Service',
                onTap: () => _openDocument(LegalDocumentType.termsOfService),
              ),
              ValueRow(
                title: 'Privacy Policy',
                onTap: () => _openDocument(LegalDocumentType.privacyPolicy),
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
