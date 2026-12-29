import 'package:flutter/material.dart';

import '../community/community_widgets.dart' show MemberName;
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart' show surfaceShadow;
import '../widgets/profile_avatar.dart';
import 'settings_widgets.dart';

/// Chooses the name on community posts, with a sample post that shows the
/// result before anyone else sees it.
class CommunityPrivacyPage extends StatefulWidget {
  const CommunityPrivacyPage({super.key});

  @override
  State<CommunityPrivacyPage> createState() => _CommunityPrivacyPageState();
}

class _CommunityPrivacyPageState extends State<CommunityPrivacyPage> {
  final _singleton = Singleton();
  bool? _realName;
  String _shownName = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final realName = await _singleton.getCommunityUseRealName();
    final shownName = await _singleton.communityDisplayName();
    if (!mounted) return;
    setState(() {
      _realName = realName;
      _shownName = shownName;
    });
  }

  Future<void> _change(bool value) async {
    await _singleton.setCommunityUseRealName(value);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final realName = _realName;
    final still = MediaQuery.disableAnimationsOf(context);
    return AppPage(
      title: 'Community privacy',
      body: realName == null
          ? const SizedBox.expand()
          : SettingsScroll(
              children: [
                GroupedSection(
                  footer:
                      'This applies to new posts and comments. Earlier ones '
                      'keep the name they were posted with.\n\n'
                      "An alias doesn't make you anonymous. Your posts stay "
                      'linked to your account, and the details you write can '
                      'tell others who you are.',
                  children: [
                    SwitchRow(
                      title: 'Show my real name',
                      subtitle: switch (realName) {
                        false =>
                          'Other members see an alias instead of your name.',
                        true when _shownName != _singleton.name.trim() =>
                          'Your profile has no name yet, so other members '
                              'still see your alias.',
                        true => 'Other members see the name in your profile.',
                      },
                      value: realName,
                      onChanged: _change,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.section),
                const SettingsHeading('Preview'),
                const SizedBox(height: AppSpace.heading),
                _SamplePost(
                  name: _shownName,
                  duration: still
                      ? Duration.zero
                      : const Duration(milliseconds: 240),
                ),
              ],
            ),
    );
  }
}

class _SamplePost extends StatelessWidget {
  final String name;
  final Duration duration;

  const _SamplePost({required this.name, required this.duration});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      label: 'Preview of a post by $name',
      liveRegion: true,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: colors.hairline),
            boxShadow: surfaceShadow(context),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.card),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Large text needs the width of the mark.
                if (!usesLargeText(context)) ...[
                  ProfileAvatar(image: '', name: name, size: 48),
                  const SizedBox(width: AppSpace.s3),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AnimatedSwitcher(
                        duration: duration,
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.centerLeft,
                          children: [...previous, ?current],
                        ),
                        child: MemberName(name, key: ValueKey<String>(name)),
                      ),
                      const SizedBox(height: AppSpace.s1),
                      Text(
                        'Good morning, everyone.',
                        style: textTheme.bodyLarge?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
