import 'package:flutter/material.dart';

import '../singleton.dart';
import '../theme/app_theme.dart';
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
    setState(() => _realName = value);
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
                SettingsLead(
                  title: realName
                      ? 'New posts show your name'
                      : 'New posts use a private name',
                  body: realName
                      ? 'Other members can see who you are.'
                      : 'Members see a made-up name in place of yours.',
                  live: true,
                ),
                const SizedBox(height: 28),
                _SamplePost(
                  name: _shownName,
                  duration: still
                      ? Duration.zero
                      : const Duration(milliseconds: 240),
                ),
                const SizedBox(height: AppSpace.tight),
                GroupedSection(
                  footer:
                      'New posts and comments use this choice. Ones you '
                      'already shared keep the name they had.',
                  children: [
                    SwitchRow(
                      title: 'Show my real name',
                      value: realName,
                      onChanged: _change,
                    ),
                  ],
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
      label: 'Sample post by $name',
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: colors.hairline),
            boxShadow: surfaceShadow(context),
          ),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ProfileAvatar(image: '', name: name, size: 48),
                const SizedBox(width: 14),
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
                        child: Text(
                          name,
                          key: ValueKey<String>(name),
                          style: textTheme.titleMedium,
                        ),
                      ),
                      const SizedBox(height: 6),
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
