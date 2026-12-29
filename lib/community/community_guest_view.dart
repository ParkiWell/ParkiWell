import 'package:flutter/material.dart';

import '../screens/account_screen.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import '../widgets/silk.dart';
import 'community_resources.dart';

/// Community for a person without a signed-in account: what an account
/// opens, then every resource, which needs none.
class CommunityGuestView extends StatelessWidget {
  final Singleton singleton;

  const CommunityGuestView({super.key, required this.singleton});

  @override
  Widget build(BuildContext context) {
    final hasAccounts = singleton.isCloudConfigured;
    return SingleChildScrollView(
      key: const PageStorageKey('community-guest-scroll'),
      physics: const BouncingScrollPhysics(),
      padding: pagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasAccounts)
            Reveal(child: _Invitation(isGuest: singleton.isGuest))
          else
            Text(
              'Member posts are not available in this version of ParkiWell. '
              'Everything below is open to you.',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          const SizedBox(height: 28),
          CommunityResources(leads: !hasAccounts),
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
    return HeroSurface(
      seed: 0.8,
      padding: const EdgeInsets.fromLTRB(26, 28, 26, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              isGuest ? 'You are not alone in this' : 'Welcome back',
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.6),
              style: textTheme.headlineLarge?.copyWith(color: Colors.white),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            isGuest
                ? "Read and share with people who live with Parkinson's. "
                      'You start with a private alias.'
                : 'Sign in to read and share with other members.',
            style: textTheme.bodyLarge?.copyWith(
              color: Colors.white.withValues(alpha: 0.92),
            ),
          ),
          const SizedBox(height: 24),
          ModernButton(
            text: isGuest ? 'Create an account' : 'Sign in',
            backgroundColor: Colors.white,
            textColor: SilkPalette.card.deep,
            onPressed: () => _open(context, signIn: !isGuest),
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: () {
              HapticUtils.lightImpact();
              _open(context, signIn: isGuest);
            },
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(AppSpace.control),
            ),
            child: Text(
              isGuest ? 'I already have an account' : 'Create an account',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
