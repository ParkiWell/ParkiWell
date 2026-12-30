import 'dart:async';

import 'package:flutter/material.dart';

import '../settings/account_snapshot.dart';
import '../settings/backup_file.dart';
import '../settings/erase_page.dart';
import '../settings/settings_widgets.dart';
import '../settings/sign_out.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import 'legal_acceptance.dart';
import 'legal_consent.dart';

/// Notes that a member agreed to storing health data in the account, and to the
/// Terms if that was missing. The caller then starts the backup.
Future<void> agreeToAccountStorage() async {
  final acceptance = LegalAcceptance.shared;
  if (!acceptance.hasAcceptedTerms) await acceptance.acceptTerms();
  await acceptance.consentToHealthData();
  Singleton().saveConsentRecord();
}

/// Asks someone who already uses ParkiWell to agree to new documents.
///
/// Someone who does not agree can still take their records with them, sign
/// out, and delete everything.
class LegalUpdateScreen extends StatefulWidget {
  const LegalUpdateScreen({super.key, required this.onComplete});

  final VoidCallback onComplete;

  /// Whether the current answers cover this person. A guest stores no health
  /// data in an account, so only the Terms apply.
  static bool get isNeeded {
    final acceptance = LegalAcceptance.shared;
    return !acceptance.hasAcceptedTerms ||
        (!Singleton().isGuest && !acceptance.hasHealthConsent);
  }

  @override
  State<LegalUpdateScreen> createState() => _LegalUpdateScreenState();
}

class _LegalUpdateScreenState extends State<LegalUpdateScreen> {
  final bool _isGuest = Singleton().isGuest;
  bool _terms = false;
  bool _showError = false;

  Future<void> _continue() async {
    if (!_terms) {
      HapticUtils.error();
      setState(() => _showError = true);
      return;
    }
    await LegalAcceptance.shared.acceptTerms();
    if (mounted) widget.onComplete();
  }

  Future<void> _continueWithAccount() async {
    await agreeToAccountStorage();
    // Backup waited for this answer.
    unawaited(Singleton().syncNow());
    if (mounted) widget.onComplete();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AmbientCanvas(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.gutter,
                  AppSpace.section,
                  AppSpace.gutter,
                  AppSpace.section,
                ),
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Updated terms and privacy',
                      style: textTheme.headlineLarge,
                    ),
                  ),
                  const SizedBox(height: AppSpace.s2),
                  Text(
                    'We updated the Terms of Service and Privacy Policy. '
                    'Review them and agree to keep using ParkiWell.',
                    style: textTheme.bodyLarge,
                  ),
                  const SizedBox(height: AppSpace.s6),
                  if (_isGuest) ...[
                    TermsAgreement(
                      isChecked: _terms,
                      onChanged: (value) => setState(() => _terms = value),
                      showError: _showError,
                    ),
                    const SizedBox(height: AppSpace.s3),
                    ModernButton(
                      text: 'Agree and continue',
                      onPressed: _continue,
                    ),
                  ] else
                    AccountConsentForm(
                      isMember: true,
                      onAgreed: _continueWithAccount,
                    ),
                  const SizedBox(height: AppSpace.section),
                  Semantics(
                    header: true,
                    child: Text(
                      'If you do not agree',
                      style: textTheme.titleLarge,
                    ),
                  ),
                  const SizedBox(height: AppSpace.s2),
                  Text(
                    'You can export your records first, and then '
                    '${_isGuest ? 'erase them from this device.' : 'sign out or delete your account.'}',
                    style: textTheme.bodyMedium,
                  ),
                  const SizedBox(height: AppSpace.s2),
                  // The Builder gives the share sheet the button it belongs to.
                  Builder(
                    builder: (context) => TextActionButton(
                      text: 'Export my records',
                      onPressed: () => saveBackupFile(context),
                    ),
                  ),
                  if (!_isGuest)
                    TextActionButton(
                      text: 'Sign out',
                      onPressed: () =>
                          confirmSignOut(context, readAccountSnapshot()),
                    ),
                  TextActionButton(
                    text: _isGuest ? 'Erase all data' : 'Delete account',
                    isDestructive: true,
                    onPressed: () => openSettingsPage<void>(
                      context,
                      ErasePage(isGuest: _isGuest),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
