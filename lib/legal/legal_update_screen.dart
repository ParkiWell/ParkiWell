import 'dart:async';

import 'package:flutter/material.dart';

import '../settings/account_snapshot.dart';
import '../settings/backup_file.dart';
import '../settings/erase_page.dart';
import '../settings/settings_widgets.dart';
import '../settings/sign_out.dart';
import '../settings/stop_online_storage.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import 'legal_acceptance.dart';
import 'legal_consent.dart';
import 'legal_document.dart' show withdrawHealthConsentLabel;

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
/// out, go on without the account, and delete everything.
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
  bool _isGuest = Singleton().isGuest;
  final AgreementKey _termsBox = GlobalKey();
  bool _terms = false;

  Future<void> _continue() async {
    if (!AgreementBox.allChecked({_termsBox: _terms})) return;
    await LegalAcceptance.shared.acceptTerms();
    if (mounted) widget.onComplete();
  }

  Future<void> _continueWithAccount() async {
    await agreeToAccountStorage();
    // Backup waited for this answer.
    unawaited(Singleton().syncNow());
    if (mounted) widget.onComplete();
  }

  /// A guest needs no consent to an account, but the Terms can still be open.
  void _continueAsGuest() {
    if (!mounted) return;
    if (LegalUpdateScreen.isNeeded) {
      setState(() => _isGuest = Singleton().isGuest);
    } else {
      widget.onComplete();
    }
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
                      boxKey: _termsBox,
                      isChecked: _terms,
                      onChanged: (value) => setState(() => _terms = value),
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
                      "If you don't agree",
                      style: textTheme.titleLarge,
                    ),
                  ),
                  const SizedBox(height: AppSpace.s2),
                  Text(
                    'You can export your records first, and then '
                    '${_isGuest ? 'erase them from this device.' : 'sign out, or delete your account with or without your records.'}',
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
                  if (!_isGuest)
                    StopOnlineStorage(
                      onDone: _continueAsGuest,
                      builder: (context, onTap, {required isWorking}) =>
                          TextActionButton(
                            text: isWorking
                                ? StopOnlineStorage.working
                                : withdrawHealthConsentLabel,
                            isDestructive: true,
                            onPressed: isWorking ? null : onTap,
                          ),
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
