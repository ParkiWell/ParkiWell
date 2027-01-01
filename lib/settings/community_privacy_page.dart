import 'package:flutter/material.dart';

import '../community/community_feed_controller.dart' show readBlockedMembers;
import '../community/community_widgets.dart' show MemberName;
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart' show surfaceDecoration;
import '../widgets/modern_button.dart' show TextActionButton;
import '../widgets/profile_avatar.dart';
import 'settings_widgets.dart';

/// Chooses the name on community posts, with a sample post that shows the
/// result before anyone else sees it, and lists the blocked members.
class CommunityPrivacyPage extends StatefulWidget {
  /// Replaces the shared instance in a test.
  @visibleForTesting
  final Singleton? singleton;

  const CommunityPrivacyPage({super.key, this.singleton});

  @override
  State<CommunityPrivacyPage> createState() => _CommunityPrivacyPageState();
}

class _CommunityPrivacyPageState extends State<CommunityPrivacyPage> {
  late final _singleton = widget.singleton ?? Singleton();
  bool? _realName;
  String _shownName = '';

  /// Names of blocked members by their id. Null until they were read.
  Map<String, String>? _blocked;

  @override
  void initState() {
    super.initState();
    _load();
    _loadBlocked();
  }

  Future<void> _loadBlocked() async {
    final blocked = await readBlockedMembers(_singleton);
    if (mounted) setState(() => _blocked = blocked);
  }

  Future<void> _unblock(String id, String name) async {
    final messenger = ScaffoldMessenger.of(context);
    await _singleton.unblockCommunityUser(id);
    showAppMessageOn(messenger, '$name unblocked');
    await _loadBlocked();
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
                  children: [
                    SwitchRow(
                      title: 'Show my real name',
                      subtitle: switch (realName) {
                        false =>
                          'Other members see an alias instead of your name.',
                        true when _shownName != _singleton.name.trim() =>
                          "You haven't added a name to your profile yet, so "
                              'other members still see your alias.',
                        true =>
                          'Your profile name is visible on your community '
                              'posts and comments.',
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
                const SizedBox(height: AppSpace.section),
                const GroupedSection(
                  header: 'Good to know',
                  children: [
                    GroupedRow(
                      title: 'Changes apply only to new posts and comments',
                      subtitle:
                          'Earlier ones keep the name you posted them under.',
                    ),
                    GroupedRow(
                      title: "An alias doesn't make you anonymous",
                      subtitle:
                          'Your posts stay linked to your account, and what '
                          'you share may reveal your identity.',
                    ),
                  ],
                ),
                if (_blocked case final blocked?) ...[
                  const SizedBox(height: AppSpace.section),
                  const SettingsHeading('Blocked members'),
                  const SizedBox(height: AppSpace.heading),
                  if (blocked.isEmpty)
                    const GroupedSection(
                      children: [
                        GroupedRow(
                          title: 'No blocked members',
                          subtitle:
                              'To block someone, open the menu on one of their '
                              'posts or comments.',
                        ),
                      ],
                    )
                  else
                    GroupedSection(
                      footer:
                          "You won't see posts or comments from these members.",
                      children: [
                        for (final MapEntry(key: id, value: name)
                            in blocked.entries)
                          _BlockedMember(
                            name: name,
                            onUnblock: () => _unblock(id, name),
                          ),
                      ],
                    ),
                ],
              ],
            ),
    );
  }
}

class _BlockedMember extends StatelessWidget {
  final String name;
  final VoidCallback onUnblock;

  const _BlockedMember({required this.name, required this.onUnblock});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpace.card,
      vertical: AppSpace.s2,
    ),
    child: AdaptiveRow(
      stackedGap: 0,
      trailing: Semantics(
        button: true,
        label: 'Unblock $name',
        excludeSemantics: true,
        onTap: onUnblock,
        child: TextActionButton(text: 'Unblock', onPressed: onUnblock),
      ),
      child: MemberName(name),
    ),
  );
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
          decoration: surfaceDecoration(context),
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
