import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'Main/home.dart';
import 'Main/manage.dart';
import 'Main/recovery.dart';
import 'Main/community.dart';
import 'Main/profile.dart';
import 'services/tutorial_service.dart';
import 'singleton.dart';
import 'theme/app_icons.dart';
import 'theme/app_theme.dart';
import 'widgets/app_page.dart';
import 'widgets/liquid_glass.dart';
import 'widgets/liquid_tab_bar.dart';
import 'widgets/tutorial_overlay.dart';

class Navbar extends StatefulWidget {
  const Navbar({super.key});

  @override
  State<Navbar> createState() => _NavbarState();
}

class _NavbarState extends State<Navbar> with SingleTickerProviderStateMixin {
  /// Runs from 0 to 1 while the selected tab replaces the previous one.
  late final AnimationController _tabFade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );

  final singleton = Singleton();
  final tutorialService = TutorialService();
  int currentIndex = 0;
  int _previousIndex = 0;
  bool _tabTransitionMovesForward = true;

  late final List<TutorialStep> _tutorialSteps;

  final GlobalKey _titleKey = GlobalKey();
  final GlobalKey _avatarKey = GlobalKey();
  final GlobalKey _settingsKey = GlobalKey();
  final GlobalKey _nextStepKey = GlobalKey();
  final GlobalKey _logSymptomKey = GlobalKey();
  final GlobalKey _motionCoachKey = GlobalKey();
  final GlobalKey _planCardKey = GlobalKey();
  final GlobalKey _logSymptomQuickActionKey = GlobalKey();
  final GlobalKey _addMedicationQuickActionKey = GlobalKey();
  final GlobalKey _medicationsToolCardKey = GlobalKey();
  final List<GlobalKey> _navItemKeys = List<GlobalKey>.generate(
    5,
    (_) => GlobalKey(),
  );

  static const List<LiquidTab> _tabs = [
    LiquidTab(
      icon: AppIcons.home,
      activeIcon: AppIcons.homeFill,
      label: 'Home',
    ),
    LiquidTab(
      icon: AppIcons.manage,
      activeIcon: AppIcons.manageFill,
      label: 'Manage',
    ),
    LiquidTab(
      icon: AppIcons.recovery,
      activeIcon: AppIcons.recoveryFill,
      label: 'Recovery',
    ),
    LiquidTab(
      icon: AppIcons.community,
      activeIcon: AppIcons.communityFill,
      label: 'Community',
    ),
    LiquidTab(
      icon: AppIcons.profile,
      activeIcon: AppIcons.profileFill,
      label: 'Profile',
    ),
  ];

  /// Tabs opened so far. A tab is built on its first visit and then kept,
  /// so its scroll position and loaded content survive a tab change.
  late final Set<int> _openedTabs = {currentIndex};

  /// Manage and Recovery are large, and building one takes long enough to
  /// see. They are built early, one at a time, while nothing moves.
  /// Community waits for a visit because it reads from the network.
  static const List<int> _earlyTabs = [1, 2];
  Timer? _earlyBuild;

  void _buildNextTabEarly() {
    _earlyBuild = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      final next = _earlyTabs
          .where((i) => !_openedTabs.contains(i))
          .firstOrNull;
      if (next == null) return;
      // A scroll or a tab change in progress keeps the frame to itself.
      if (!SchedulerBinding.instance.hasScheduledFrame) {
        setState(() => _openedTabs.add(next));
      }
      _buildNextTabEarly();
    });
  }

  @override
  void initState() {
    super.initState();
    _buildNextTabEarly();
    currentIndex = singleton.page;
    _lastSeenName = singleton.name;
    _lastSeenImage = singleton.image;
    _lastSeenPersistenceFailed = singleton.localPersistenceFailed;
    _tabFade.value = 1;
    singleton.addListener(_onSingletonPageChange);
    tutorialService.addListener(_onTourChange);
    _tutorialSteps = _buildTutorialSteps();
  }

  /// Counts finished tours. Home and Recovery are keyed by it, so a scroll
  /// that the tour made does not stay afterwards.
  int _tourRuns = 0;
  bool _tourWasActive = false;

  void _onTourChange() {
    final active = tutorialService.isActive;
    if (_tourWasActive && !active && mounted) {
      setState(() => _tourRuns += 1);
    }
    _tourWasActive = active;
  }

  @override
  void dispose() {
    _earlyBuild?.cancel();
    _tabFade.dispose();
    singleton.removeListener(_onSingletonPageChange);
    tutorialService.removeListener(_onTourChange);
    super.dispose();
  }

  void _onTabTapped(int index) => _setCurrentIndex(index, syncSingleton: true);

  void _switchTabForTutorial(int index) {
    if (!mounted) return;
    _setCurrentIndex(index, syncSingleton: true);
  }

  String _lastSeenName = '';
  String _lastSeenImage = '';
  bool _lastSeenPersistenceFailed = false;

  void _onSingletonPageChange() {
    if (!mounted) return;
    final targetIndex = singleton.page;
    if (targetIndex != currentIndex) {
      _setCurrentIndex(targetIndex, syncSingleton: false);
      return;
    }
    // Rebuild only when something this scaffold actually renders changed;
    // a bare setState here made every sync tick and community persist
    // rebuild the whole active tab tree.
    if (singleton.name != _lastSeenName ||
        singleton.image != _lastSeenImage ||
        singleton.localPersistenceFailed != _lastSeenPersistenceFailed) {
      _lastSeenName = singleton.name;
      _lastSeenImage = singleton.image;
      _lastSeenPersistenceFailed = singleton.localPersistenceFailed;
      setState(() {});
    }
  }

  String _appBarTitle() {
    if (currentIndex != 0) return _tabs[currentIndex].label;
    return _timeGreeting();
  }

  /// The Home title. It holds no name so it fits the bar at large text
  /// sizes; the avatar beside it carries the identity.
  String _timeGreeting() {
    final now = DateTime.now();
    final hour = now.hour;

    final List<String> pool;
    if (hour >= 5 && hour < 12) {
      pool = const [
        'Good morning',
        'Morning',
        'Welcome back',
        'Have a great day',
      ];
    } else if (hour >= 12 && hour < 17) {
      pool = const [
        'Good afternoon',
        'Welcome back',
        'Great to see you',
        'Hope you\'re well',
      ];
    } else if (hour >= 17 && hour < 21) {
      pool = const [
        'Good evening',
        'Welcome back',
        'Great to see you',
        'Evening',
      ];
    } else {
      pool = const [
        'Good evening',
        'Welcome back',
        'Winding down',
        'Rest well',
      ];
    }

    // Stable for the whole day so the header doesn't flicker between
    // rebuilds, but rotates day to day.
    final seed = now.year * 400 + now.month * 31 + now.day;
    return pool[seed % pool.length];
  }

  void _setCurrentIndex(int index, {required bool syncSingleton}) {
    if (index == currentIndex) return;

    setState(() {
      _previousIndex = currentIndex;
      _tabTransitionMovesForward = index > currentIndex;
      currentIndex = index;
      _openedTabs.add(index);
      if (syncSingleton) {
        singleton.setPage(index);
      }
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _tabFade.value = 1;
    } else {
      _tabFade.forward(from: 0);
    }
  }

  void _popToNavbarRoot() {
    final navigator = Navigator.of(context);
    navigator.popUntil((route) => route.isFirst);
  }

  /// The guided tour. Every target is on a tab of this shell, so the
  /// overlay that wraps the shell can always spotlight it.
  List<TutorialStep> _buildTutorialSteps() {
    void showTab(int index) {
      _popToNavbarRoot();
      _switchTabForTutorial(index);
    }

    return <TutorialStep>[
      TutorialStep(
        title: 'Welcome to ParkiWell',
        description:
            'This short tour shows where things are. It takes about a '
            'minute, and you can replay it from Settings.',
        actionLabel: 'Start tour',
        onStepStarted: () => showTab(0),
      ),
      TutorialStep(
        targetKey: _nextStepKey,
        title: 'Your next step',
        description:
            'Home opens with the next thing to do. When a dose is due, you '
            'can record it here with one tap. Your whole day is below.',
        onStepStarted: () => showTab(0),
      ),
      TutorialStep(
        targetKey: _logSymptomKey,
        title: 'Record a symptom',
        description:
            'Use this when you notice a change. Choose what it is and how '
            'strong it feels, then save.',
        onStepStarted: () => showTab(0),
      ),
      TutorialStep(
        targetKey: _motionCoachKey,
        title: 'Motion coach',
        description:
            'Your camera follows an exercise, counts each movement, and '
            'tells you how to improve the next one. Video stays on this '
            'phone.',
        onStepStarted: () => showTab(0),
        optional: true,
      ),
      TutorialStep(
        targetKey: _addMedicationQuickActionKey,
        title: 'Add your medications',
        description:
            'Manage keeps your records. Add each medication with its days '
            'and dose times, and ParkiWell can remind you.',
        onStepStarted: () => showTab(1),
      ),
      TutorialStep(
        targetKey: _planCardKey,
        title: 'Practice with a plan',
        description:
            'Recovery holds guided speech and movement sessions. Tap Edit '
            'goal to choose how many you want each week.',
        onStepStarted: () => showTab(2),
      ),
      TutorialStep(
        targetKey: _navItemKeys[3],
        title: 'Community',
        description:
            'Read and share with other people who live with Parkinson\'s. '
            'Your posts use a private alias unless you choose your name.',
        onStepStarted: () => showTab(3),
        tooltipPosition: TutorialTooltipPosition.above,
      ),
      if (singleton.isCloudConfigured && singleton.isGuest)
        TutorialStep(
          targetKey: _navItemKeys[4],
          title: 'Sign in when you want to',
          description:
              'ParkiWell works without an account. To back up your records or '
              'post in Community, open Profile and choose Apple, Google, or '
              'email. You come back to the app when you finish.',
          onStepStarted: () => showTab(4),
          tooltipPosition: TutorialTooltipPosition.above,
        ),
      TutorialStep(
        targetKey: _settingsKey,
        title: 'Settings',
        description:
            'Change the theme, set medication reminders, and export your '
            'data here.',
        onStepStarted: () => showTab(4),
      ),
      TutorialStep(
        title: 'You are ready',
        description:
            'A good first step is to add a medication or log how you feel '
            'today.',
        actionLabel: 'Done',
        onStepStarted: () => showTab(0),
      ),
    ];
  }

  bool _hasCustomImage() {
    return singleton.image.isNotEmpty &&
        singleton.image != 'images/711128.png' &&
        !singleton.image.contains('711128');
  }

  Widget _buildNavbarAvatar(AppColors colors) {
    if (_hasCustomImage()) {
      if (singleton.image.startsWith('images/')) {
        return Image.asset(
          singleton.image,
          fit: BoxFit.cover,
          width: 48,
          height: 48,
          errorBuilder: (_, _, _) => _buildInitialsAvatar(colors),
        );
      }
      return Image.file(
        // Decode at display size, not photo size.
        cacheWidth: 144,
        File(singleton.image),
        fit: BoxFit.cover,
        width: 48,
        height: 48,
        errorBuilder: (_, _, _) => _buildInitialsAvatar(colors),
      );
    }
    return _buildInitialsAvatar(colors);
  }

  Widget _buildInitialsAvatar(AppColors colors) {
    final displayName = singleton.name != '[Name]' && singleton.name.isNotEmpty
        ? singleton.name
        : 'User';
    final initial = displayName.isNotEmpty ? displayName[0].toUpperCase() : 'U';

    return SizedBox(
      width: 48,
      height: 48,
      child: Center(
        child: Text(
          initial,
          // The circle has a fixed size, so the initial stops growing at
          // 1.3x.
          textScaler: MediaQuery.textScalerOf(
            context,
          ).clamp(maxScaleFactor: 1.3),
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(color: colors.textPrimary),
        ),
      ),
    );
  }

  /// The tab bar sits a little into the home indicator zone, as the system
  /// tab bar does, and keeps 12 pixels of clearance on devices without one.
  double _tabBarBottomGap(MediaQueryData media) =>
      math.max(media.viewPadding.bottom - 14, 12.0);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final media = MediaQuery.of(context);

    return TutorialOverlay(
      steps: _tutorialSteps,
      // The canvas sits behind the whole Scaffold, so its glow runs under
      // the title with no seam.
      child: AmbientCanvas(
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          backgroundColor: Colors.transparent,
          // The body runs under both bars. Scaffold reports their extents to
          // the tabs as MediaQuery padding.
          extendBody: true,
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(kAppTopBarHeight),
            child: _buildTopBar(colors),
          ),
          // Content dissolves under the title and runs behind the tab bar,
          // where the glass refracts it.
          body: BelowTopBar(child: _buildBody()),
          bottomNavigationBar: Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, _tabBarBottomGap(media)),
            child: LiquidTabBar(
              tabs: _tabs,
              currentIndex: currentIndex,
              onSelected: _onTabTapped,
              itemKeys: _navItemKeys,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    final tabs = _buildTabs();
    if (!singleton.localPersistenceFailed) return tabs;

    final media = MediaQuery.of(context);
    return Column(
      children: [
        SizedBox(height: media.padding.top),
        Semantics(
          liveRegion: true,
          child: Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            // Fixed pair (not theme tokens): 6.4:1 in both themes.
            decoration: BoxDecoration(
              color: const Color(0xFFB91C1C),
              borderRadius: BorderRadius.circular(AppRadius.control),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: const Text(
              'Your data is not being saved on this device right '
              'now. Restart the app; if this keeps happening, '
              'contact support.',
              style: TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
        ),
        Expanded(
          // The warning already clears the top bar.
          child: MediaQuery(
            data: media.copyWith(padding: media.padding.copyWith(top: 0)),
            child: tabs,
          ),
        ),
      ],
    );
  }

  Widget _buildTopBar(AppColors colors) {
    final onProfile = currentIndex == 4;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return AnimatedSwitcher(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      // The outgoing title leaves at once so two titles never overlap.
      layoutBuilder: (currentChild, _) =>
          currentChild ?? const SizedBox.shrink(),
      child: AppTopBar(
        key: ValueKey<int>(currentIndex),
        large: true,
        title: _appBarTitle(),
        titleKey: _titleKey,
        actions: [
          GlassIconButton(
            key: _settingsKey,
            icon: AppIcons.settings,
            tooltip: 'Settings',
            onPressed: () => Navigator.pushNamed(context, '/settingsScreen'),
          ),
          // Profile has its own edit button, and a shortcut to the open tab
          // would do nothing.
          if (!onProfile) _buildAvatarButton(colors),
        ],
      ),
    );
  }

  /// The profile shortcut: a 48 pixel glass circle with the photo or the
  /// initial.
  Widget _buildAvatarButton(AppColors colors) {
    return Semantics(
      button: true,
      label: 'Profile',
      onTap: () => _onTabTapped(4),
      child: ExcludeSemantics(
        child: GestureDetector(
          onTap: () => _onTabTapped(4),
          behavior: HitTestBehavior.opaque,
          child: Glass(
            key: _avatarKey,
            borderRadius: BorderRadius.circular(24),
            shadow: false,
            child: ClipOval(
              child: SizedBox(
                width: 48,
                height: 48,
                child: _buildNavbarAvatar(colors),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Every opened tab, with only the selected one painted. Hidden tabs keep
  /// their state, and their tickers stop.
  Widget _buildTabs() {
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final index in _openedTabs.toList()..sort())
          _TabLayer(
            key: ValueKey<int>(index),
            progress: _tabFade,
            isCurrent: index == currentIndex,
            isLeaving: index == _previousIndex && index != currentIndex,
            movesForward: _tabTransitionMovesForward,
            child: _buildTab(index),
          ),
      ],
    );
  }

  Widget _buildTab(int index) {
    switch (index) {
      case 0:
        return HomeScreen(
          key: ValueKey<String>('home-tab-$_tourRuns'),
          nextStepKey: _nextStepKey,
          logSymptomKey: _logSymptomKey,
          motionCoachKey: _motionCoachKey,
        );
      case 1:
        return ManageScreen(
          logSymptomQuickActionKey: _logSymptomQuickActionKey,
          addMedicationQuickActionKey: _addMedicationQuickActionKey,
          medicationsToolCardKey: _medicationsToolCardKey,
        );
      case 2:
        return RecoveryScreen(
          key: PageStorageKey<String>('recovery-tab-$_tourRuns'),
          planCardKey: _planCardKey,
        );
      case 3:
        return const CommunityScreen();
      case 4:
        return const ProfileScreen();
      default:
        return const HomeScreen();
    }
  }
}

/// One tab of the shell. The arriving tab fades in with a short slide, and
/// the leaving tab fades out under it.
class _TabLayer extends StatelessWidget {
  final Animation<double> progress;
  final bool isCurrent;
  final bool isLeaving;
  final bool movesForward;
  final Widget child;

  const _TabLayer({
    super.key,
    required this.progress,
    required this.isCurrent,
    required this.isLeaving,
    required this.movesForward,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final content = RepaintBoundary(child: child);
    return AnimatedBuilder(
      animation: progress,
      child: content,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(progress.value);
        final visible = isCurrent || (isLeaving && progress.value < 1);
        final direction = movesForward ? 1.0 : -1.0;
        return Offstage(
          offstage: !visible,
          child: TickerMode(
            enabled: isCurrent,
            child: IgnorePointer(
              ignoring: !isCurrent,
              child: FractionalTranslation(
                translation: Offset(
                  isCurrent
                      ? 0.04 * direction * (1 - t)
                      : -0.03 * direction * t,
                  0,
                ),
                child: Opacity(
                  opacity: isCurrent ? t : (1 - t * 1.6).clamp(0.0, 1.0),
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
