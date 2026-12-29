import 'package:flutter/material.dart';

import '../screens/account_screen.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart';
import '../widgets/modern_button.dart';
import 'community_resources.dart';

/// Community for a person without a signed-in account: what an account
/// opens, then every resource, which needs none.
class CommunityGuestView extends StatelessWidget {
  final Singleton singleton;

  const CommunityGuestView({super.key, required this.singleton});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: const PageStorageKey('community-guest-scroll'),
      physics: const BouncingScrollPhysics(),
      padding: pagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (singleton.isCloudConfigured)
            _Invitation(isGuest: singleton.isGuest)
          else
            Text(
              'Community posts are not available in this version of ParkiWell. '
              'You can still use the resources below.',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          const SizedBox(height: AppSpace.section),
          const CommunityResources(),
        ],
      ),
    );
  }
}

class _Invitation extends StatelessWidget {
  /// False for a member whose session ended, who needs to sign in.
  final bool isGuest;

  const _Invitation({required this.isGuest});

  void _open(BuildContext context, {required bool signIn}) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AccountScreen(startInSignIn: signIn),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            isGuest
                ? "Connect with the Parkinson's community"
                : 'Sign in to view the community',
            style: textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: AppSpace.s2),
        Text(
          isGuest
              ? 'Ask questions, share experiences, and learn from others living '
                    "with Parkinson's. You need an account to read and write "
                    'posts. Your posts show an alias unless you choose to use '
                    'your name.'
              : 'You need to be signed in to read and write posts.',
          style: textTheme.bodyLarge?.copyWith(
            color: context.colors.textSecondary,
          ),
        ),
        const SizedBox(height: AppSpace.s6),
        ModernButton(
          text: isGuest ? 'Create an account' : 'Sign in',
          onPressed: () => _open(context, signIn: !isGuest),
        ),
        const SizedBox(height: AppSpace.s2),
        TextActionButton(
          text: isGuest ? 'Sign in' : 'Create an account',
          onPressed: () => _open(context, signIn: isGuest),
        ),
      ],
    );
  }
}
