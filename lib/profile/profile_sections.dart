import 'package:flutter/material.dart';

import '../screens/account_screen.dart';
import '../settings/backup_file.dart';
import '../settings/settings_widgets.dart' show openSettingsPage;
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/soft_breaks.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/liquid_glass.dart' show surfaceDecoration;
import '../widgets/modern_button.dart';
import '../widgets/profile_avatar.dart';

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
    // A long name needs the width of the word at large text sizes.
    final edit = large
        ? Icon(
            AppIcons.edit,
            size: scaledIconSize(context, 24),
            color: context.colors.primary,
          )
        : Text(
            name == null ? 'Add' : 'Edit',
            style: textTheme.labelLarge?.copyWith(
              color: context.colors.primary,
            ),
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
          child: Row(
            children: [
              ProfileAvatar(image: image, name: name, size: 56),
              const SizedBox(width: AppSpace.s4),
              Expanded(child: identity),
              const SizedBox(width: AppSpace.s3),
              edit,
            ],
          ),
        ),
      ),
    );
  }
}

/// Where the records of a guest are, and how to keep a copy. It stays small,
/// because the settings below are what most visits to Profile are for. "Backup and
/// data" there has the details.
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
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final large = usesLargeText(context);
    final actions = _actions(context);
    // The button says the same, and large text needs the lines.
    final line = large
        ? null
        : accountsAvailable
        ? "Your records aren't backed up online."
        : hasRecords
        ? 'Export a backup file to keep a copy.'
        : null;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s4,
        AppSpace.s3,
        AppSpace.s4,
        AppSpace.s3,
      ),
      decoration: surfaceDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Row(
              children: [
                Icon(
                  AppIcons.phone,
                  size: scaledIconSize(context, 24),
                  color: context.colors.primary,
                ),
                const SizedBox(width: AppSpace.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      WholeWordText(
                        'Stored only on this device',
                        style: textTheme.titleSmall,
                      ),
                      if (line != null)
                        WholeWordText(line, style: textTheme.bodyMedium),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s2),
            if (large)
              for (final (index, action) in actions.indexed) ...[
                if (index > 0) const SizedBox(height: AppSpace.s2),
                action,
              ]
            else
              Row(
                children: [
                  for (final (index, action) in actions.indexed) ...[
                    if (index > 0) const SizedBox(width: AppSpace.s2),
                    Expanded(child: action),
                  ],
                ],
              ),
          ],
        ],
      ),
    );
  }

  List<Widget> _actions(BuildContext context) => [
    if (accountsAvailable) ...[
      _SmallButton('Create an account', (context) {
        openSettingsPage<bool>(context, const AccountScreen());
      }),
      _SmallButton('Sign in', (context) {
        openSettingsPage<bool>(
          context,
          const AccountScreen(startInSignIn: true),
        );
      }, isQuiet: true),
    ] else if (hasRecords)
      const _SmallButton('Export a backup file', saveBackupFile),
  ];
}

/// A button for something that is offered but not asked for.
class _SmallButton extends StatelessWidget {
  const _SmallButton(this.text, this.onPressed, {this.isQuiet = false});

  final String text;

  /// Gets the context of the button. A share sheet opens from there.
  final void Function(BuildContext context) onPressed;
  final bool isQuiet;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return TextButton(
      style: TextButton.styleFrom(
        minimumSize: const Size(64, AppSpace.target),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.s3,
          vertical: AppSpace.s2,
        ),
        backgroundColor: isQuiet ? null : colors.primaryTint,
        foregroundColor: isQuiet ? colors.primary : colors.onPrimaryTint,
        shape: const StadiumBorder(),
        textStyle: Theme.of(context).textTheme.titleSmall,
      ),
      onPressed: () => onPressed(context),
      child: Text(
        text,
        textAlign: TextAlign.center,
        textScaler: buttonTextScaler(context),
      ),
    );
  }
}
