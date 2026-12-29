import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/soft_breaks.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/canvas_rows.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;
import '../widgets/modern_button.dart';
import '../widgets/status_card.dart';

class _Resource {
  final String title;
  final String description;
  final String url;

  const _Resource(this.title, this.description, this.url);
}

const String _helplineNumber = '1-800-473-4636';

const _Resource _specialist = _Resource(
  'Find a specialist',
  "Movement disorder specialists and care teams, from the Parkinson's "
      'Foundation',
  'https://www.parkinson.org/living-with-parkinsons/finding-care',
);

const List<_Resource> _education = [
  _Resource(
    'Daily living guides',
    "From the Parkinson's Foundation",
    'https://www.parkinson.org/living-with-parkinsons',
  ),
  _Resource(
    'Exercise videos',
    "From Power for Parkinson's",
    'https://www.powerforparkinsons.org/youtube',
  ),
  _Resource(
    "Parkinson's research",
    "From the Parkinson's Foundation",
    'https://www.parkinson.org/research',
  ),
];

const _Resource _events = _Resource(
  'Events calendar',
  "Webinars, support groups, and meetups, from the Parkinson's Foundation",
  'https://www.parkinson.org/events',
);

Future<void> _openLink(BuildContext context, String title, String url) async {
  HapticUtils.lightImpact();
  final messenger = ScaffoldMessenger.of(context);
  final uri = Uri.parse(url);
  if (await canLaunchUrl(uri) &&
      await launchUrl(uri, mode: LaunchMode.externalApplication)) {
    return;
  }
  showAppMessageOn(messenger, "Couldn't open $title. Try again.");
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
    'the helpline page',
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
  showAppMessageOn(
    messenger,
    "This device can't make calls. Dial 988 from a phone.",
  );
}

/// Help and links that need no account, urgent help first and apart from
/// the rest.
class CommunityResources extends StatelessWidget {
  const CommunityResources({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatusCard(
          title: 'Urgent help',
          tone: StatusTone.attention,
          lines: const [
            'In an emergency, call your local emergency number.',
            'In a mental health crisis in the US, call or text 988.',
          ],
          actions: [
            ModernButton(
              text: 'Call 988',
              icon: AppIcons.call,
              isOutlined: true,
              onPressed: () => _callCrisisLine(context),
            ),
          ],
        ),
        _ResourceGroup(
          title: 'Helpline and specialists',
          rows: [
            CanvasRow(
              title: "Call the Parkinson's Foundation Helpline",
              subtitle: usesLargeText(context)
                  ? withSoftBreaks(_helplineNumber)
                  : _helplineNumber,
              semanticLabel:
                  "Call the Parkinson's Foundation Helpline, $_helplineNumber",
              trailing: const _RowMark(AppIcons.call),
              onTap: () => _callHelpline(context),
            ),
            const _LinkRow(_specialist),
          ],
        ),
        _ResourceGroup(
          title: 'Daily living, exercise, and research',
          rows: [for (final resource in _education) _LinkRow(resource)],
        ),
        const _ResourceGroup(
          title: 'Events and support groups',
          rows: [_LinkRow(_events)],
        ),
        const SizedBox(height: AppSpace.s4),
        Text(
          'Phone numbers are for people in the United States. Links open '
          'outside ParkiWell.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _ResourceGroup extends StatelessWidget {
  final String title;
  final List<Widget> rows;

  const _ResourceGroup({required this.title, required this.rows});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: AppSpace.section),
      SectionHeading(title: title),
      const SizedBox(height: AppSpace.s1),
      for (final (index, row) in rows.indexed) ...[
        if (index > 0) Divider(height: 1, color: context.colors.divider),
        row,
      ],
    ],
  );
}

class _LinkRow extends StatelessWidget {
  final _Resource resource;

  const _LinkRow(this.resource);

  @override
  Widget build(BuildContext context) => CanvasRow(
    title: resource.title,
    subtitle: resource.description,
    semanticLabel:
        '${resource.title}. ${resource.description}. Opens outside ParkiWell',
    trailing: const _RowMark(AppIcons.external),
    onTap: () => _openLink(context, resource.title, resource.url),
  );
}

/// What a tap on the row does: a call, or a page outside the app.
class _RowMark extends StatelessWidget {
  final IconData icon;

  const _RowMark(this.icon);

  @override
  Widget build(BuildContext context) => Icon(
    icon,
    size: scaledIconSize(context, 20),
    color: context.colors.primary,
  );
}
