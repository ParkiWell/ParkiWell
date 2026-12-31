import 'package:flutter/material.dart';

import '../screens/account_screen.dart';
import '../settings/settings_widgets.dart' show openSettingsPage;
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart';
import '../widgets/modern_button.dart';
import '../widgets/status_card.dart';
import 'community_resources.dart';

/// Community for a person without a signed-in account: what an account gives and
/// stores, then every resource, which needs none.
class CommunityGuestView extends StatelessWidget {
  final Singleton singleton;

  const CommunityGuestView({super.key, required this.singleton});

  @override
  Widget build(BuildContext context) {
    return PageScroll(
      key: const PageStorageKey('community-guest-scroll'),
      physics: const BouncingScrollPhysics(),
      padding: pagePadding(context, top: 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const TabTitle('Community'),
          const SizedBox(height: AppSpace.s2),
          if (singleton.isCloudConfigured)
            _Invitation(isGuest: singleton.isGuest)
          else
            Text(
              "Community posts aren't available in this version of ParkiWell. "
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

  @override
  Widget build(BuildContext context) {
    void open({required bool signIn}) =>
        openSettingsPage<bool>(context, AccountScreen(startInSignIn: signIn));
    return StatusCard(
      title: 'Join the community',
      icon: AppIcons.community,
      leadsWithActions: true,
      lines: [
        'Connect with others, ask questions, and share your experiences.',
        if (isGuest)
          'An account is required to participate, and it also stores your '
              'health records online. You can browse the resources below '
              'without one.'
        else
          'You can browse the resources below without signing in.',
      ],
      actions: [
        ModernButton(
          text: isGuest ? 'Create an account' : 'Sign in',
          onPressed: () => open(signIn: !isGuest),
        ),
        TextActionButton(
          text: isGuest ? 'Sign in' : 'Create an account',
          onPressed: () => open(signIn: isGuest),
        ),
      ],
    );
  }
}
