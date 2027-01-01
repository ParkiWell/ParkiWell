import 'package:flutter/material.dart';

import '../screens/account_screen.dart';
import '../settings/settings_widgets.dart' show openSettingsPage;
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../widgets/modern_button.dart';
import '../widgets/status_card.dart';

/// The feed for a person without a signed-in account: what an account gives and
/// stores, and the ways to one.
class CommunityGuestView extends StatelessWidget {
  final Singleton singleton;

  const CommunityGuestView({super.key, required this.singleton});

  @override
  Widget build(BuildContext context) {
    if (!singleton.isCloudConfigured) {
      return const StatusCard(
        title: "Community posts aren't available",
        icon: AppIcons.community,
        lines: [
          "This version of ParkiWell doesn't support accounts. You can still "
              'use everything under Resources.',
        ],
      );
    }
    void open({required bool signIn}) =>
        openSettingsPage<bool>(context, AccountScreen(startInSignIn: signIn));
    final isGuest = singleton.isGuest;
    return StatusCard(
      title: 'Join the community',
      icon: AppIcons.community,
      leadsWithActions: true,
      lines: [
        'Ask questions and share your experience with other members.',
        if (isGuest)
          'You need an account to take part, and creating one also stores your '
              'health records online. You can browse the resources without '
              'an account.'
        else
          'Sign in to read and write posts. You can browse the resources '
              'without signing in.',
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
