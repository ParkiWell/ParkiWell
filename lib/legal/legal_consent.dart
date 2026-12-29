import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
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
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        onTap: () {
          HapticUtils.lightImpact();
          _open(context);
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            child: Text.rich(
              TextSpan(
                text: 'By continuing, you accept the ',
                children: [
                  TextSpan(
                    text: 'Terms and Privacy',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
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
      showDragHandle: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DocumentRow(
                icon: AppIcons.document,
                title: 'Terms of Service',
                detail: 'What you agree to when you use ParkiWell',
                onTap: () => _read(sheet, LegalDocumentType.termsOfService),
              ),
              const SizedBox(height: 12),
              _DocumentRow(
                icon: AppIcons.privacy,
                title: 'Privacy Policy',
                detail: 'What is stored, where, and who can see it',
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

class _DocumentRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onTap;

  const _DocumentRow({
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(AppRadius.card),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Icon(icon, size: 26, color: colors.primary),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: text.titleLarge),
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      style: text.bodyMedium?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Icon(AppIcons.forward, size: 18, color: colors.textTertiary),
            ],
          ),
        ),
      ),
    );
  }
}
