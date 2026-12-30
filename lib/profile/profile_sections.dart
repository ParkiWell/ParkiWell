import 'package:flutter/material.dart';

import '../screens/account_screen.dart';
import '../settings/settings_widgets.dart' show openSettingsPage;
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/soft_breaks.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/modern_button.dart';
import '../widgets/profile_avatar.dart';
import '../widgets/status_card.dart';

/// The person: their photo, their name, the account they use, and the button
/// that edits the profile.
class ProfileHeader extends StatelessWidget {
  final String image;

  /// Null until the person gives a name.
  final String? name;

  /// The address of the account, or that there is none.
  final String? account;
  final VoidCallback onEdit;

  const ProfileHeader({
    super.key,
    required this.image,
    required this.name,
    required this.account,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final large = usesLargeText(context);
    final account = this.account;
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: WholeWordText(
            name ?? 'Set up your profile',
            style: textTheme.headlineSmall,
          ),
        ),
        if (account != null) ...[
          const SizedBox(height: AppSpace.hair),
          Text(
            large ? withSoftBreaks(account) : account,
            semanticsLabel: account,
            style: textTheme.bodyMedium,
          ),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flex(
          // A long name needs the full width at large text sizes.
          direction: large ? Axis.vertical : Axis.horizontal,
          mainAxisSize: large ? MainAxisSize.min : MainAxisSize.max,
          crossAxisAlignment: large
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            ProfileAvatar(image: image, name: name, size: 76),
            const SizedBox(width: AppSpace.s4, height: AppSpace.s3),
            if (large) identity else Expanded(child: identity),
          ],
        ),
        const SizedBox(height: AppSpace.s4),
        ModernButton(
          text: name == null ? 'Add name and photo' : 'Edit profile',
          isOutlined: true,
          onPressed: onEdit,
        ),
      ],
    );
  }
}

/// Where the records of a guest are, and the account that would back them up.
class AccountInvitation extends StatelessWidget {
  const AccountInvitation({super.key});

  @override
  Widget build(BuildContext context) => StatusCard(
    title: 'Saved only on this device',
    icon: AppIcons.phone,
    leadsWithActions: true,
    lines: const [
      'Create an account to back up your records and participate in the '
          'community.',
    ],
    actions: [
      ModernButton(
        text: 'Create an account',
        onPressed: () => openSettingsPage<bool>(context, const AccountScreen()),
      ),
      TextActionButton(
        text: 'Sign in',
        onPressed: () => openSettingsPage<bool>(
          context,
          const AccountScreen(startInSignIn: true),
        ),
      ),
    ],
  );
}
