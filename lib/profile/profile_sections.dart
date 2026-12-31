import 'package:flutter/material.dart';

import '../screens/account_screen.dart';
import '../settings/backup_file.dart';
import '../settings/settings_widgets.dart' show openSettingsPage;
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/soft_breaks.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/modern_button.dart';
import '../widgets/profile_avatar.dart';
import '../widgets/status_card.dart';

/// The person: their photo, their name, and the account they use. All of it
/// opens the sheet that edits the profile.
class ProfileHeader extends StatelessWidget {
  final String image;

  /// Null until the person gives a name.
  final String? name;

  /// The address of the account.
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
    final title = name ?? 'Add your name';
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        WholeWordText(title, style: textTheme.titleLarge),
        if (account != null) ...[
          const SizedBox(height: AppSpace.hair),
          Text(
            large ? withSoftBreaks(account) : account,
            style: textTheme.bodyMedium,
          ),
        ],
      ],
    );
    final edit = Text(
      name == null ? 'Add' : 'Edit',
      textScaler: buttonTextScaler(context),
      style: textTheme.labelLarge?.copyWith(color: context.colors.primary),
    );
    return Semantics(
      container: true,
      button: true,
      label: [title, ?account, if (name != null) 'Edit profile'].join(', '),
      onTap: onEdit,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.control),
        onTap: () {
          HapticUtils.lightImpact();
          onEdit();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.s2),
          child: Flex(
            // A long name needs the full width at large text sizes.
            direction: large ? Axis.vertical : Axis.horizontal,
            mainAxisSize: large ? MainAxisSize.min : MainAxisSize.max,
            crossAxisAlignment: large
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              ProfileAvatar(image: image, name: name, size: 56),
              const SizedBox(width: AppSpace.s4, height: AppSpace.s3),
              if (large) identity else Expanded(child: identity),
              const SizedBox(width: AppSpace.s3, height: AppSpace.s2),
              edit,
            ],
          ),
        ),
      ),
    );
  }
}

/// Where the records of a guest are, and the two ways to keep a copy.
class GuestRecordsCard extends StatelessWidget {
  const GuestRecordsCard({
    super.key,
    required this.hasRecords,
    required this.accountsAvailable,
  });

  /// Whether a backup file would contain anything.
  final bool hasRecords;
  final bool accountsAvailable;

  @override
  Widget build(BuildContext context) => StatusCard(
    title: 'Stored only on this device',
    icon: AppIcons.phone,
    leadsWithActions: true,
    lines: [
      "ParkiWell doesn't receive your health records.",
      if (hasRecords)
        'Export a backup file to keep a copy'
            '${accountsAvailable ? ', or create an account to back up your '
                      'records online' : ''}.'
      else if (accountsAvailable)
        'Create an account to back up your records and join the community.',
    ],
    actions: [
      if (hasRecords)
        // The share sheet needs the button that it belongs to.
        Builder(
          builder: (context) => ModernButton(
            text: 'Export a backup file',
            isOutlined: true,
            onPressed: () => saveBackupFile(context),
          ),
        ),
      if (accountsAvailable) ..._account(context),
    ],
  );

  /// One row where it fits, so that the settings below stay in view.
  List<Widget> _account(BuildContext context) {
    final create = ModernButton(
      text: 'Create an account',
      isOutlined: true,
      onPressed: () => openSettingsPage<bool>(context, const AccountScreen()),
    );
    final signIn = TextActionButton(
      text: 'Sign in',
      onPressed: () => openSettingsPage<bool>(
        context,
        const AccountScreen(startInSignIn: true),
      ),
    );
    return usesLargeText(context) || MediaQuery.sizeOf(context).width < 390
        ? [create, signIn]
        : [
            Row(
              children: [
                Expanded(flex: 3, child: create),
                const SizedBox(width: AppSpace.s2),
                Expanded(flex: 2, child: signIn),
              ],
            ),
          ];
  }
}
