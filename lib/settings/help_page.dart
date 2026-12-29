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
      // Without a version the line stays hidden.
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
          const SizedBox(height: 8),
          Center(child: ParkiWellMark(size: 72, color: colors.primary)),
          const SizedBox(height: 14),
          Text(
            'ParkiWell',
            textAlign: TextAlign.center,
            style: textTheme.headlineMedium,
          ),
          if (_version != null) ...[
            const SizedBox(height: 4),
            Text(
              'Version $_version',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium,
            ),
          ],
          const SizedBox(height: AppSpace.section),
          GroupedSection(
            children: [ValueRow(title: 'Replay the tour', onTap: _replayTour)],
          ),
          const SizedBox(height: 20),
          CanvasRow(
            title: 'Terms of Service',
            onTap: () => _openDocument(LegalDocumentType.termsOfService),
          ),
          Divider(color: colors.divider),
          CanvasRow(
            title: 'Privacy Policy',
            onTap: () => _openDocument(LegalDocumentType.privacyPolicy),
          ),
          const SizedBox(height: 28),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'ParkiWell helps you keep track. It does not give medical '
              'advice, so talk with your care team before you change any '
              'treatment.',
              style: textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}
