import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_modal.dart';
import '../widgets/app_page.dart'
    show GroupedRow, GroupedSection, scaledIconSize;
import '../widgets/modern_button.dart';
import '../widgets/sheet_frame.dart';
import 'legal_acceptance.dart';
import 'legal_document.dart' show withdrawHealthConsentLabel;
import 'legal_document_screen.dart';

/// A box that a person checks to agree to [text].
///
/// The whole row toggles it. [error] appears under the text when someone
/// continues without checking the box.
class AgreementBox extends StatelessWidget {
  const AgreementBox({
    super.key,
    required this.text,
    required this.isChecked,
    required this.onChanged,
    this.error,
  });

  final String text;
  final bool isChecked;
  final ValueChanged<bool> onChanged;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    void toggle() {
      HapticUtils.selectionClick();
      onChanged(!isChecked);
    }

    return Semantics(
      checked: isChecked,
      label: [text, ?error].join(' '),
      onTap: toggle,
      excludeSemantics: true,
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          side: BorderSide(
            color: error != null ? colors.error : colors.border,
            width: error != null ? 2 : 1.2,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: toggle,
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.s4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      isChecked ? AppIcons.boxChecked : AppIcons.box,
                      size: scaledIconSize(context, 28),
                      color: isChecked ? colors.primary : colors.textSecondary,
                    ),
                    const SizedBox(width: AppSpace.s3),
                    Expanded(child: Text(text, style: textTheme.bodyMedium)),
                  ],
                ),
                if (error case final error?) ...[
                  const SizedBox(height: AppSpace.s2),
                  Text(
                    error,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The agreement to the Terms of Service, with a way to read both documents.
class TermsAgreement extends StatelessWidget {
  const TermsAgreement({
    super.key,
    required this.isChecked,
    required this.onChanged,
    this.showError = false,
  });

  static const String text =
      'I am 18 or older, and I have read and agree to the Terms of Service '
      'and Privacy Policy.';

  final bool isChecked;
  final ValueChanged<bool> onChanged;
  final bool showError;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AgreementBox(
        text: text,
        isChecked: isChecked,
        onChanged: onChanged,
        error: showError && !isChecked ? 'Check the box to continue.' : null,
      ),
      const SizedBox(height: AppSpace.s2),
      TextActionButton(
        text: usesLargeText(context)
            ? 'Read the documents'
            : 'Read the Terms and Privacy Policy',
        onPressed: () => showLegalDocuments(context),
      ),
    ],
  );
}

/// Lists the documents that apply to everyone.
void showLegalDocuments(BuildContext context) {
  HapticUtils.lightImpact();
  showAppSheet<void>(
    context: context,
    builder: (sheet) => SheetFrame(
      title: 'Terms and privacy',
      child: SingleChildScrollView(
        child: GroupedSection(
          children: [
            GroupedRow(
              icon: AppIcons.document,
              title: 'Terms of Service',
              subtitle: 'What you agree to when you use ParkiWell',
              onTap: () =>
                  openLegalDocument(sheet, LegalDocumentType.termsOfService),
            ),
            GroupedRow(
              icon: AppIcons.privacy,
              title: 'Privacy Policy',
              subtitle: 'What is stored, where, and who receives it',
              onTap: () =>
                  openLegalDocument(sheet, LegalDocumentType.privacyPolicy),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Asks for what is still missing before an account can hold health data:
/// agreement to the current Terms, and consent to store health data.
///
/// The consent names the data, the purpose, who receives it, and how to
/// withdraw, because state health privacy laws require each of them in the
/// request itself.
///
/// The form stores nothing. [onAgreed] saves the answers, once it is certain
/// whose they are.
class AccountConsentForm extends StatefulWidget {
  const AccountConsentForm({
    super.key,
    required this.onAgreed,
    this.isMember = false,
  });

  final VoidCallback onAgreed;

  /// Whether the account already exists and holds records.
  final bool isMember;

  @override
  State<AccountConsentForm> createState() => _AccountConsentFormState();
}

class _AccountConsentFormState extends State<AccountConsentForm> {
  final bool _asksTerms = !LegalAcceptance.shared.hasAcceptedTerms;
  bool _terms = false;
  bool _health = false;
  bool _showErrors = false;

  void _continue() {
    if (!_health || (_asksTerms && !_terms)) {
      HapticUtils.error();
      setState(() => _showErrors = true);
      return;
    }
    widget.onAgreed();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    Widget fact(String title, String body) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          WholeWordText(title, style: textTheme.titleSmall),
          const SizedBox(height: 2),
          WholeWordText(body, style: textTheme.bodyMedium),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: WholeWordText(
            'How your health records are stored',
            style: textTheme.titleLarge,
          ),
        ),
        const SizedBox(height: AppSpace.heading),
        fact(
          'What is stored',
          'Symptoms, medications, doses, practice sessions, and Motion Coach '
              'results, including records already on this device.',
        ),
        fact(
          'Why',
          'To back up your records and make them available across your '
              'devices. '
              '${widget.isMember ? "Records already in your account stay "
                        "there. New records aren't uploaded until you agree." : 'Nothing is stored online until you create an account '
                        'or sign in.'}',
        ),
        fact(
          'Who receives it',
          'ParkiWell and its database provider, Supabase. Health records are '
              'not sold or used for ads.',
        ),
        fact(
          'How to withdraw',
          'In Profile, open Backup and data and choose '
              '"$withdrawHealthConsentLabel". This deletes your account, its '
              'online records, and your community posts and comments. '
              "You'll keep the records stored on this device.",
        ),
        AgreementBox(
          text:
              'I consent to ParkiWell storing and using my health data as '
              'described here.',
          isChecked: _health,
          onChanged: (value) => setState(() => _health = value),
          error: _showErrors && !_health ? 'Check the box to continue.' : null,
        ),
        const SizedBox(height: AppSpace.s3),
        if (_asksTerms)
          TermsAgreement(
            isChecked: _terms,
            onChanged: (value) => setState(() => _terms = value),
            showError: _showErrors,
          ),
        const SizedBox(height: AppSpace.s3),
        ModernButton(text: 'Agree and continue', onPressed: _continue),
      ],
    );
  }
}
