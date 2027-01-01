import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show FocusSemanticEvent;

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

/// Finds an [AgreementBox] for [AgreementBox.allChecked].
typedef AgreementKey = GlobalKey<AgreementBoxState>;

/// A box that a person checks to agree to [text]. The whole row toggles it.
///
/// A page gives each box an [AgreementKey] and asks [allChecked] before it
/// continues.
class AgreementBox extends StatefulWidget {
  const AgreementBox({
    super.key,
    required this.text,
    required this.isChecked,
    required this.onChanged,
  });

  static const String error = 'Check the box to continue.';

  final String text;
  final bool isChecked;
  final ValueChanged<bool> onChanged;

  /// Returns whether every one of [boxes] is checked. The page passes its own
  /// answers, because a box shows the last one only after the next frame.
  ///
  /// The others show [error]. The page scrolls to the first of them, and a
  /// screen reader goes there and reads it. The button that asks can be a
  /// screen away from the box at large text.
  static bool allChecked(Map<AgreementKey, bool> boxes) {
    final missing = [
      for (final MapEntry(key: box, value: isChecked) in boxes.entries)
        if (!isChecked) box.currentState,
    ];
    if (missing.isEmpty) return true;
    HapticUtils.error();
    for (final box in missing) {
      box?._showError();
    }
    unawaited(missing.first?._comeIntoView());
    return false;
  }

  @override
  State<AgreementBox> createState() => AgreementBoxState();
}

class AgreementBoxState extends State<AgreementBox> {
  /// Whether someone tried to continue without this box.
  bool _wasMissing = false;

  void _showError() => setState(() => _wasMissing = true);

  Future<void> _comeIntoView() async {
    final frames = WidgetsBinding.instance;
    // The error makes the box taller, so it has to be laid out first.
    await frames.endOfFrame;
    // The second pass matters for a box taller than the page. It brings back
    // the top, where the error is.
    for (final edge in const [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      if (!mounted) return;
      await Scrollable.ensureVisible(
        context,
        alignmentPolicy: edge,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : AppMotion.standard,
      );
    }
    // A screen reader can only go to what the last frame has put on screen.
    await frames.endOfFrame;
    if (!mounted) return;
    context.findRenderObject()?.sendSemanticsEvent(const FocusSemanticEvent());
  }

  @override
  Widget build(BuildContext context) {
    final isChecked = widget.isChecked;
    final hasError = _wasMissing && !isChecked;
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    void toggle() {
      HapticUtils.selectionClick();
      widget.onChanged(!isChecked);
    }

    return Semantics(
      container: true,
      checked: isChecked,
      // The error comes first, because the agreement can be long.
      label: [if (hasError) AgreementBox.error, widget.text].join(' '),
      onTap: toggle,
      excludeSemantics: true,
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          side: BorderSide(
            color: hasError ? colors.error : colors.border,
            width: hasError ? 2 : 1.2,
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
                // Above the text, because at large text a long agreement does
                // not fit on the screen with it.
                if (hasError) ...[
                  Text(
                    AgreementBox.error,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AppSpace.s2),
                ],
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      isChecked ? AppIcons.boxChecked : AppIcons.box,
                      size: scaledIconSize(context, 28),
                      color: isChecked ? colors.primary : colors.textSecondary,
                    ),
                    const SizedBox(width: AppSpace.s3),
                    Expanded(
                      child: Text(widget.text, style: textTheme.bodyMedium),
                    ),
                  ],
                ),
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
    required this.boxKey,
    required this.isChecked,
    required this.onChanged,
  });

  static const String text =
      'I am 18 or older, and I have read and agree to the Terms of Service '
      'and Privacy Policy.';

  final AgreementKey boxKey;
  final bool isChecked;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AgreementBox(
        key: boxKey,
        text: text,
        isChecked: isChecked,
        onChanged: onChanged,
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
  final AgreementKey _healthBox = GlobalKey();
  final AgreementKey _termsBox = GlobalKey();
  bool _terms = false;
  bool _health = false;

  void _continue() {
    final answers = {_healthBox: _health, if (_asksTerms) _termsBox: _terms};
    if (AgreementBox.allChecked(answers)) widget.onAgreed();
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
          key: _healthBox,
          text:
              'I consent to ParkiWell storing and using my health data as '
              'described here.',
          isChecked: _health,
          onChanged: (value) => setState(() => _health = value),
        ),
        const SizedBox(height: AppSpace.s3),
        if (_asksTerms)
          TermsAgreement(
            boxKey: _termsBox,
            isChecked: _terms,
            onChanged: (value) => setState(() => _terms = value),
          ),
        const SizedBox(height: AppSpace.s3),
        ModernButton(text: 'Agree and continue', onPressed: _continue),
      ],
    );
  }
}
