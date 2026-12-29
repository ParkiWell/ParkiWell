import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/canvas_rows.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/silk.dart';

class _Resource {
  final String title;
  final String description;
  final String url;

  const _Resource(this.title, this.description, this.url);
}

const List<(String, List<_Resource>)> _groups = [
  (
    'Find care and people',
    [
      _Resource(
        'Find a specialist',
        'Movement disorder experts',
        'https://www.parkinson.org/living-with-parkinsons/finding-care',
      ),
      _Resource(
        'Events calendar',
        'Webinars, support groups, and meetups',
        'https://www.parkinson.org/events',
      ),
    ],
  ),
  (
    'Learn',
    [
      _Resource(
        'Daily living guides',
        'Practical help for each day',
        'https://www.parkinson.org/living-with-parkinsons',
      ),
      _Resource(
        'Educational videos',
        "From Power for Parkinson's",
        'https://www.powerforparkinsons.org/youtube',
      ),
      _Resource(
        'Latest research',
        'Recent studies and findings',
        'https://www.parkinson.org/research',
      ),
    ],
  ),
];

Future<void> _openLink(BuildContext context, String title, String url) async {
  HapticUtils.lightImpact();
  final messenger = ScaffoldMessenger.of(context);
  final uri = Uri.parse(url);
  if (await canLaunchUrl(uri)) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
    return;
  }
  messenger.showSnackBar(SnackBar(content: Text('$title could not open.')));
}

Future<void> _callHelpline(BuildContext context) async {
  final uri = Uri.parse('tel:+18004734636');
  if (await canLaunchUrl(uri)) {
    await launchUrl(uri);
    return;
  }
  // A tablet cannot call, so it gets the support page of the same group.
  if (!context.mounted) return;
  await _openLink(
    context,
    'The helpline page',
    'https://www.parkinson.org/resources-support',
  );
}

Future<void> _callCrisisLine(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final uri = Uri.parse('tel:988');
  if (await canLaunchUrl(uri)) {
    await launchUrl(uri);
    return;
  }
  messenger.showSnackBar(
    const SnackBar(
      content: Text('This device cannot call. Dial 988 from a phone.'),
    ),
  );
}

/// Help and links that need no account, urgent help first.
class CommunityResources extends StatelessWidget {
  /// Puts urgent help on the one silk surface of the screen. False uses a
  /// plain surface, for a screen that already has one.
  final bool leads;

  const CommunityResources({super.key, required this.leads});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (leads)
          const HeroSurface(seed: 3.6, child: _UrgentHelp(onSilk: true))
        else
          const GlassSurface(child: _UrgentHelp(onSilk: false)),
        for (final (title, resources) in _groups) ...[
          const SizedBox(height: AppSpace.section),
          CanvasHeading(title: title),
          const SizedBox(height: 4),
          for (final resource in resources)
            CanvasRow(
              title: resource.title,
              subtitle: resource.description,
              semanticLabel:
                  '${resource.title}. ${resource.description}. Opens outside '
                  'ParkiWell',
              trailing: Icon(
                AppIcons.external,
                size: 20,
                color: colors.primary,
              ),
              onTap: () => _openLink(context, resource.title, resource.url),
            ),
        ],
        const SizedBox(height: 12),
        Text(
          'These links open outside ParkiWell.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _UrgentHelp extends StatelessWidget {
  final bool onSilk;

  const _UrgentHelp({required this.onSilk});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final ink = onSilk ? Colors.white : colors.textPrimary;
    final body = textTheme.bodyLarge?.copyWith(
      color: onSilk ? Colors.white.withValues(alpha: 0.92) : null,
    );
    final callCrisisLine = TextButton(
      onPressed: () {
        HapticUtils.lightImpact();
        _callCrisisLine(context);
      },
      style: TextButton.styleFrom(
        foregroundColor: onSilk ? Colors.white : colors.primary,
        minimumSize: const Size.fromHeight(AppSpace.control),
        shape: StadiumBorder(
          side: BorderSide(
            color: onSilk ? Colors.white.withValues(alpha: 0.7) : colors.border,
            width: 1.2,
          ),
        ),
      ),
      child: const Text('Call 988', style: TextStyle(fontSize: 17)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Urgent help',
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 1.6),
            style: (onSilk ? textTheme.headlineMedium : textTheme.headlineSmall)
                ?.copyWith(color: ink),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'In an emergency, call your local emergency number. In a mental '
          'health crisis in the US, call or text 988.',
          style: body,
        ),
        const SizedBox(height: 16),
        callCrisisLine,
        const SizedBox(height: 26),
        Text(
          "Questions about Parkinson's",
          style: textTheme.titleLarge?.copyWith(color: ink),
        ),
        const SizedBox(height: 4),
        Text(
          "The Parkinson's Foundation Helpline is 1-800-473-4636.",
          style: body,
        ),
        const SizedBox(height: 16),
        ModernButton(
          text: 'Call the helpline',
          icon: AppIcons.call,
          isOutlined: !onSilk,
          backgroundColor: onSilk ? Colors.white : null,
          textColor: onSilk ? SilkPalette.card.deep : null,
          onPressed: () => _callHelpline(context),
        ),
      ],
    );
  }
}
