import 'package:flutter/material.dart';

import '../screens/account_screen.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/soft_breaks.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/edit_profile_sheet.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/profile_avatar.dart';
import '../widgets/status_card.dart';
import 'account_snapshot.dart';
import 'settings_widgets.dart';

/// Who is using the app: a photo, a name, and the account.
class AccountHeader extends StatelessWidget {
  final AccountSnapshot account;

  const AccountHeader({super.key, required this.account});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final large = usesLargeText(context);
    final email = account.email;

    final avatar = ProfileAvatar(
      image: Singleton().image,
      name: account.name,
      size: 64,
    );
    final edit = GlassIconButton(
      icon: AppIcons.edit,
      tooltip: 'Edit profile',
      onPressed: () => showEditProfileSheet(context),
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            account.name ??
                (account.isGuest ? 'Guest profile' : 'Your profile'),
            style: textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: AppSpace.s1),
        if (account.isGuest)
          Text(
            'Using ParkiWell without an account',
            style: textTheme.bodyMedium,
          )
        else if (email != null)
          Text(
            large ? withSoftBreaks(email) : email,
            semanticsLabel: email,
            style: textTheme.bodyMedium,
          ),
      ],
    );

    // Large text needs the full width, so the photo moves above the name.
    if (large) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [avatar, const Spacer(), edit]),
          const SizedBox(height: AppSpace.s4),
          words,
        ],
      );
    }
    return Row(
      children: [
        avatar,
        const SizedBox(width: AppSpace.s4),
        Expanded(child: words),
        const SizedBox(width: AppSpace.s3),
        edit,
      ],
    );
  }
}

/// Where a guest's records are, and the account that would back them up.
class AccountInvitation extends StatelessWidget {
  const AccountInvitation({super.key});

  @override
  Widget build(BuildContext context) => StatusCard(
    title: 'Records stored on this device',
    icon: AppIcons.phone,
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
