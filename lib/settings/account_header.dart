import 'package:flutter/material.dart';

import '../screens/account_screen.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart';
import '../widgets/edit_profile_sheet.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/profile_avatar.dart';
import 'account_snapshot.dart';
import 'settings_widgets.dart';

/// Who is using the app and where their records are, in large type on the
/// canvas.
class AccountHeader extends StatelessWidget {
  final AccountSnapshot account;

  const AccountHeader({super.key, required this.account});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final status = describeBackup(account, DateTime.now());
    final (icon, tint) = switch (status.state) {
      BackupState.onThisPhone => (AppIcons.phone, colors.textSecondary),
      BackupState.working => (AppIcons.refresh, colors.primary),
      BackupState.upToDate => (AppIcons.checkCircle, colors.success),
      BackupState.waiting => (AppIcons.clock, colors.textSecondary),
      BackupState.attention => (AppIcons.warning, colors.warning),
    };

    final avatar = ProfileAvatar(
      image: Singleton().image,
      name: account.name,
      size: 76,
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
            account.name ?? 'Your ParkiWell',
            textScaler: leadScaler(context),
            style: textTheme.headlineMedium,
          ),
        ),
        if (!account.isGuest && account.email != null) ...[
          const SizedBox(height: 4),
          Text(account.email!, style: textTheme.bodyMedium),
        ],
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  icon,
                  size: scaledIconSize(context, 20),
                  color: tint,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  status.title,
                  style: textTheme.bodyMedium?.copyWith(
                    color: status.state == BackupState.attention
                        ? colors.warning
                        : colors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    // Large text needs the full width, so the photo moves above the name.
    if (MediaQuery.textScalerOf(context).scale(10) > 13) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [avatar, const Spacer(), edit]),
          const SizedBox(height: 16),
          words,
        ],
      );
    }
    return Row(
      children: [
        avatar,
        const SizedBox(width: 18),
        Expanded(child: words),
        const SizedBox(width: 12),
        edit,
      ],
    );
  }
}

/// Offers an account to a guest: once, in plain words, with what it adds.
class AccountInvitation extends StatelessWidget {
  const AccountInvitation({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: colors.hairline),
        boxShadow: surfaceShadow(context),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'An account backs up your records and lets you join the '
              'community.',
              style: textTheme.bodyLarge,
            ),
            const SizedBox(height: 20),
            ModernButton(
              text: 'Create an account',
              onPressed: () =>
                  openSettingsPage<bool>(context, const AccountScreen()),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => openSettingsPage<bool>(
                context,
                const AccountScreen(startInSignIn: true),
              ),
              child: const Text('Sign in'),
            ),
          ],
        ),
      ),
    );
  }
}
