import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_feedback.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/canvas_rows.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;
import '../widgets/modern_button.dart';

class _Resource {
  final String title;

  /// What someone finds there. Null when the title already says it.
  final String? description;
  final String source;
  final String url;

  const _Resource(this.title, this.source, this.url, {this.description});
}

const String _helplineNumber = '1-800-473-4636';

// The hours, the languages, and the free call are from
// https://www.parkinson.org/resources-support/helpline, checked on December 30,
// 2026.
const String _helplineDays = 'Monday to Friday';
const String _helplineHours = '9:00 AM to 7:00 PM Eastern Time';
const String _helplineLanguages = 'English and Spanish';
const String _helplineCost = 'Toll-free';

const _Resource _specialist = _Resource(
  'Find a specialist',
  "Parkinson's Foundation",
  'https://www.parkinson.org/living-with-parkinsons/finding-care',
  description: 'Movement disorder specialists and care teams',
);

const List<_Resource> _education = [
  _Resource(
    'Daily living guides',
    "Parkinson's Foundation",
    'https://www.parkinson.org/living-with-parkinsons',
  ),
  _Resource(
    'Exercise videos',
    "Power for Parkinson's",
    'https://www.powerforparkinsons.org/youtube',
  ),
  _Resource(
    "Parkinson's research",
    "Parkinson's Foundation",
    'https://www.parkinson.org/research',
  ),
];

const _Resource _events = _Resource(
  'Events calendar',
  "Parkinson's Foundation",
  'https://www.parkinson.org/events',
  description: 'Webinars, support groups, and meetups',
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

/// The label of every button that calls [callCrisisLine].
const String callCrisisLineLabel = 'Call the 988 crisis line';

/// What to say when [callCrisisLine] returns false.
const String noPhoneForCrisisLine =
    "This device can't make calls. Dial 988 from a phone.";

/// Opens the phone with the crisis line of the US. Returns whether this device
/// can call.
Future<bool> callCrisisLine() async {
  final uri = Uri.parse('tel:988');
  if (!await canLaunchUrl(uri)) return false;
  await launchUrl(uri);
  return true;
}

Future<void> _callCrisisLine(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  if (await callCrisisLine()) return;
  showAppMessageOn(messenger, noPhoneForCrisisLine);
}

/// Help and links that need no account, the phone numbers first.
class CommunityResources extends StatelessWidget {
  const CommunityResources({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _PhoneSupport(),
        const _ResourceGroup(
          title: 'Specialists',
          rows: [_LinkRow(_specialist)],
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
          'Phone numbers are for the United States. Links open outside '
          'ParkiWell.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// The helpline with what to know before calling it, and the number for a crisis
/// in one short row.
class _PhoneSupport extends StatelessWidget {
  const _PhoneSupport();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final large = usesLargeText(context);
    const facts = FactsLine([
      (AppIcons.calendar, _helplineDays),
      (AppIcons.clock, _helplineHours),
      (AppIcons.language, _helplineLanguages),
      (AppIcons.checkMark, _helplineCost),
    ]);
    final call = ModernButton(
      // Large text leaves out the icon, which says that this is a call. A small
      // phone has no room for the word either.
      text: large && MediaQuery.sizeOf(context).width >= 390
          ? 'Call $_helplineNumber'
          : _helplineNumber,
      semanticLabel:
          "Call the Parkinson's Foundation Helpline, $_helplineNumber",
      icon: AppIcons.call,
      isOutlined: true,
      prefersOneLine: true,
      onPressed: () => _callHelpline(context),
    );
    return GroupedSection(
      header: 'Phone support',
      footer: 'In an emergency, call your local emergency number.',
      children: [
        Padding(
          padding: const EdgeInsets.all(AppSpace.card),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              WholeWordText(
                "Parkinson's Foundation Helpline",
                style: textTheme.titleSmall,
              ),
              SizedBox(height: large ? AppSpace.s3 : AppSpace.s2),
              large ? call : facts,
              const SizedBox(height: AppSpace.s3),
              large ? facts : call,
            ],
          ),
        ),
        GroupedRow(
          title: '988 crisis line',
          subtitle: 'Mental health crisis in the US. Call or text.',
          trailing: const _RowMark(AppIcons.call),
          onTap: () => _callCrisisLine(context),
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
    subtitle: [?resource.description, resource.source].join('\n'),
    semanticLabel: [
      resource.title,
      ?resource.description,
      resource.source,
      'Opens outside ParkiWell',
    ].join('. '),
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
