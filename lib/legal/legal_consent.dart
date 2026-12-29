import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart' show GroupedRow, GroupedSection;
import '../widgets/sheet_frame.dart';
import 'legal_document_screen.dart';

/// The agreement line under an action that starts using ParkiWell.
///
/// The whole line is one 48 pixel target. It opens a sheet where each
/// document has a full-width row, so nobody has to hit a word in a sentence.
class LegalConsent extends StatelessWidget {
  const LegalConsent({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: colors.textSecondary);
    final document = TextStyle(
      color: colors.textPrimary,
      fontWeight: FontWeight.w600,
    );
    return Semantics(
      button: true,
      hint: 'Opens both documents',
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.control),
        onTap: () {
          HapticUtils.lightImpact();
          _open(context);
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: 48,
            minWidth: double.infinity,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.s2),
            child: Text.rich(
              TextSpan(
                text: 'By continuing, you agree to the ',
                children: [
                  TextSpan(text: 'Terms of Service', style: document),
                  const TextSpan(text: ' and '),
                  TextSpan(text: 'Privacy Policy', style: document),
                  const TextSpan(text: '.'),
                ],
              ),
              textAlign: TextAlign.center,
              style: style,
            ),
          ),
        ),
      ),
    );
  }

  void _open(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheet) => SheetFrame(
        title: 'Terms and privacy',
        child: SingleChildScrollView(
          child: GroupedSection(
            children: [
              GroupedRow(
                icon: AppIcons.document,
                title: 'Terms of Service',
                subtitle: 'What you agree to when you use ParkiWell',
                onTap: () => _read(sheet, LegalDocumentType.termsOfService),
              ),
              GroupedRow(
                icon: AppIcons.privacy,
                title: 'Privacy Policy',
                subtitle: 'What is stored, where, and who can see it',
                onTap: () => _read(sheet, LegalDocumentType.privacyPolicy),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _read(BuildContext sheet, LegalDocumentType type) {
    HapticUtils.selectionClick();
    Navigator.of(sheet).push(
      MaterialPageRoute<void>(builder: (_) => LegalDocumentScreen(type: type)),
    );
  }
}
