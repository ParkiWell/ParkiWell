import 'package:flutter/material.dart';

import '../legal/legal_document.dart' show withdrawHealthConsentLabel;
import '../screens/account_screen.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/soft_breaks.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import 'account_snapshot.dart';
import 'erase_page.dart';
import 'settings_widgets.dart';
import 'sign_out.dart';
import 'stop_online_storage.dart';

/// The account of a member, and the two ways to end its use on this device.
class AccountPage extends StatefulWidget {
  /// Replaced in tests, which have no backend to sign in to.
  final AccountReader readAccount;

  const AccountPage({super.key, this.readAccount = readAccountSnapshot});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final _singleton = Singleton();
  late AccountSnapshot _account = widget.readAccount();

  @override
  void initState() {
    super.initState();
    _singleton.addListener(_onChange);
  }

  @override
  void dispose() {
    _singleton.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    final next = widget.readAccount();
    if (next == _account) return;
    // The sign-out dialog also offers to go on without the account, and nothing
    // on this page is about a guest.
    if (next.isGuest && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.pop(context);
      return;
    }
    setState(() => _account = next);
  }

  @override
  Widget build(BuildContext context) {
    final account = _account;
    final exists = account.deletion != DeletionState.gone;
    return AppPage(
      title: 'Account',
      body: SettingsScroll(
        children: [
          GroupedSection(
            children: [
              _SessionRow(account),
              if (!exists)
                ValueRow(
                  title: 'Continue without an account',
                  subtitle: 'Your records stay on this device.',
                  onTap: () => confirmLeaveAccount(context),
                )
              else if (!account.signedIn)
                ValueRow(
                  title: 'Sign in again',
                  onTap: () => openSettingsPage<bool>(
                    context,
                    const AccountScreen(startInSignIn: true),
                  ),
                ),
              _SignOutRow(onTap: () => confirmSignOut(context, account)),
            ],
          ),
          const SizedBox(height: AppSpace.section),
          GroupedSection(
            children: [
              // An account that is gone cannot be deleted again.
              ValueRow(
                title: exists ? 'Delete account' : 'Erase all data',
                subtitle: exists
                    ? 'Permanently deletes your account and your records, both '
                          'online and on this device.'
                    : 'Permanently erases your records from this device.',
                isDestructive: true,
                onTap: () => openSettingsPage<void>(
                  context,
                  ErasePage(isGuest: !exists),
                ),
              ),
              if (account.signedIn && exists)
                StopOnlineStorage(
                  builder: (context, onTap, {required isWorking}) => ValueRow(
                    title: withdrawHealthConsentLabel,
                    subtitle: isWorking
                        ? StopOnlineStorage.working
                        : 'Your records stay on this device.',
                    isDestructive: true,
                    onTap: onTap,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Whether someone is signed in, in the words of the Account row in Profile.
String describeSession(AccountSnapshot account) =>
    account.deletion == DeletionState.gone
    ? 'No account'
    : account.signedIn
    ? 'Signed in'
    : 'Signed out';

class _SessionRow extends StatelessWidget {
  final AccountSnapshot account;

  const _SessionRow(this.account);

  @override
  Widget build(BuildContext context) {
    final title = describeSession(account);
    final email = account.email;
    return Semantics(
      container: true,
      label: [title, ?email].join(', '),
      excludeSemantics: true,
      child: GroupedRow(
        title: title,
        subtitle: email != null && usesLargeText(context)
            ? withSoftBreaks(email)
            : email,
      ),
    );
  }
}

/// It opens a question and no page, so it has no chevron.
class _SignOutRow extends StatelessWidget {
  final VoidCallback onTap;

  const _SignOutRow({required this.onTap});

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: GroupedRow(
        title: 'Sign out',
        subtitle: 'Removes your records from this device.',
        chevron: false,
        onTap: () {
          HapticUtils.lightImpact();
          onTap();
        },
      ),
    ),
  );
}
