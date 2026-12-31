import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'Main/home.dart';
import 'Main/manage.dart';
import 'Main/recovery.dart';
import 'Main/community.dart';
import 'Main/profile.dart';
import 'motion_coach/motion_analysis.dart' show motionCoachAvailable;
import 'services/tutorial_service.dart';
import 'singleton.dart';
import 'theme/app_icons.dart';
import 'theme/app_theme.dart';
import 'utils/haptic_utils.dart';
import 'widgets/accessibility_scope.dart';
import 'widgets/app_page.dart';
import 'widgets/liquid_glass.dart';
import 'widgets/liquid_tab_bar.dart';
import 'widgets/settle_touches.dart';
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
    duration: AppMotion.standard,
  );

  final singleton = Singleton();
  AppTab _current = AppTab.home;
  AppTab _previous = AppTab.home;
  bool _tabTransitionMovesForward = true;

  late final List<TutorialStep> _tutorialSteps = _buildTutorialSteps();

  /// The tabs in the bar, which the tour points at.
  final Map<AppTab, GlobalKey> _tabKeys = {
    for (final tab in AppTab.values) tab: GlobalKey(),
  };

  static const Map<AppTab, LiquidTab> _tabs = {
    AppTab.home: LiquidTab(
      icon: AppIcons.home,
      activeIcon: AppIcons.homeFill,
      label: 'Home',
    ),
    AppTab.health: LiquidTab(
      icon: AppIcons.health,
      activeIcon: AppIcons.healthFill,
      label: 'Health',
    ),
    AppTab.practice: LiquidTab(
      icon: AppIcons.practice,
      activeIcon: AppIcons.practiceFill,
      label: 'Practice',
    ),
    AppTab.community: LiquidTab(
      icon: AppIcons.community,
      activeIcon: AppIcons.communityFill,
      label: 'Community',
    ),
    AppTab.profile: LiquidTab(
      icon: AppIcons.profile,
      activeIcon: AppIcons.profileFill,
      label: 'Profile',
    ),
  };

  /// Tabs opened so far. A tab is built on its first visit and then kept,
  /// so its scroll position and loaded content survive a tab change.
  late final Set<AppTab> _openedTabs = {_current};

  /// The scroll view that each tab shows.
  final Map<AppTab, ScrollController> _scrolls = {
    for (final tab in AppTab.values) tab: ScrollController(),
  };

  /// Runs for a moment after a tab has opened.
  Timer? _justOpened;

  /// Health is large, and building it takes long enough to see, so it is
  /// built early while nothing moves. Practice and Community wait for a visit
  /// because they contact YouTube and the community server.
  static const List<AppTab> _earlyTabs = [AppTab.health];
  Timer? _earlyBuild;

  void _buildNextTabEarly() {
    _earlyBuild = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      final next = _earlyTabs
          .where((tab) => !_openedTabs.contains(tab))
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
    _current = singleton.page;
    _lastSeenPersistenceFailed = singleton.localPersistenceFailed;
    _tabFade.value = 1;
    singleton.addListener(_onSingletonPageChange);
  }

  @override
  void dispose() {
    _earlyBuild?.cancel();
    _justOpened?.cancel();
    for (final scroll in _scrolls.values) {
      scroll.dispose();
    }
    _tabFade.dispose();
    singleton.removeListener(_onSingletonPageChange);
    super.dispose();
  }

  void _onTabTapped(int index) {
    final tab = AppTab.values[index];
    tab == _current ? _returnToTop() : _select(tab, syncSingleton: true);
  }

  /// Scrolls the shown tab back to its title. The second tap of a tremor also
  /// lands on the tab that the first one opened, and must not lose its place.
  void _returnToTop() {
    if (_justOpened?.isActive ?? false) return;
    final scroll = _scrolls[_current]!;
    if (!scroll.hasClients) return;
    HapticUtils.selectionClick();
    if (MediaQuery.disableAnimationsOf(context)) {
      scroll.jumpTo(0);
    } else {
      unawaited(
        scroll.animateTo(0, duration: AppMotion.slow, curve: AppMotion.curve),
      );
    }
  }

  bool _lastSeenPersistenceFailed = false;

  void _onSingletonPageChange() {
    if (!mounted) return;
    final target = singleton.page;
    if (target != _current) {
      _select(target, syncSingleton: false);
      return;
    }
    // The warning above the tabs is all that this scaffold shows from the
    // store. A rebuild for every other change would reach the whole tab.
    if (singleton.localPersistenceFailed != _lastSeenPersistenceFailed) {
      setState(
        () => _lastSeenPersistenceFailed = singleton.localPersistenceFailed,
      );
    }
  }

  void _select(AppTab tab, {required bool syncSingleton}) {
    if (tab == _current) return;

    _justOpened?.cancel();
    _justOpened = Timer(kTouchSettle, () {});
    setState(() {
      _previous = _current;
      _tabTransitionMovesForward = tab.index > _current.index;
      _current = tab;
      _openedTabs.add(tab);
      if (syncSingleton) {
        singleton.setPage(tab);
      }
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _tabFade.value = 1;
    } else {
      _tabFade.forward(from: 0);
    }
  }

  /// The guided tour goes through the five tabs. Each step opens a tab and
  /// points at its button, which stays in the same place whatever the tab shows.
  List<TutorialStep> _buildTutorialSteps() {
    TutorialStep step(AppTab tab, String description, {TabView? view}) =>
        TutorialStep(
          targetKey: _tabKeys[tab],
          title: _tabs[tab]!.label,
          description: description,
          tooltipPosition: TutorialTooltipPosition.above,
          onStepStarted: () {
            Navigator.of(context).popUntil((route) => route.isFirst);
            view == null ? singleton.setPage(tab) : singleton.openView(view);
          },
        );

    return [
      step(
        AppTab.home,
        "See what's planned for today, record your doses, and log symptoms.",
      ),
      step(
        AppTab.health,
        'Manage your medications, log symptoms, and look back at your health '
        'history.',
        view: TabView.medications,
      ),
      step(
        AppTab.practice,
        motionCoachAvailable
            ? 'Find exercises with Motion Coach, movement and speech videos, '
                  'and your past practice sessions.'
            : 'Find movement and speech videos and your past practice '
                  'sessions.',
        view: TabView.practicePlan,
      ),
      step(
        AppTab.community,
        'Find helplines and resources for daily life. With an account, you '
        'can also read and share posts.',
      ),
      step(
        AppTab.profile,
        'Manage your reminders, backup, and preferences. You can take this '
        'tour again from Help and about.',
      ),
    ];
  }

  /// The tab bar sits a little into the home indicator zone, as the system
  /// tab bar does, and keeps 12 pixels of clearance on devices without one.
  double _tabBarBottomGap(MediaQueryData media) =>
      math.max(media.viewPadding.bottom - 14, 12.0);

  /// Opacity of the canvas color behind the tab bar, from its top to the bottom
  /// of the screen. Most of it is below the labels. The glass then has content to
  /// refract, and no sharp text shows under the bar.
  static const List<double> _glassScrim = [0, 0.35, 0.94, 1];

  /// An opaque bar hides what is behind it, so content fades out sooner.
  static const List<double> _solidScrim = [0, 0.86, 1];

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final media = MediaQuery.of(context);
    final solid = usesSolidSurfaces(context);

    return TutorialOverlay(
      steps: _tutorialSteps,
      onEnd: () => singleton.setPage(AppTab.home),
      // The canvas sits behind the whole Scaffold, so its glow runs under
      // the title with no seam.
      child: AmbientCanvas(
        // A tap on the status bar of an iPhone returns this scroll view to the
        // top.
        child: PrimaryScrollController(
          controller: _scrolls[_current]!,
          child: Scaffold(
            resizeToAvoidBottomInset: false,
            backgroundColor: Colors.transparent,
            // The body runs behind the tab bar, where the glass refracts it.
            // Scaffold reports the height of the bar to the tabs as MediaQuery
            // padding.
            extendBody: true,
            body: FocusTraversalGroup(child: _buildBody()),
            bottomNavigationBar: FocusTraversalGroup(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      for (final alpha in solid ? _solidScrim : _glassScrim)
                        colors.background.withValues(alpha: alpha),
                    ],
                    stops: solid
                        ? const [0, 0.36, 1]
                        : const [0, 0.42, 0.86, 1],
                  ),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    14,
                    12,
                    _tabBarBottomGap(media),
                  ),
                  child: SettleTouches.afterReturn(
                    child: LiquidTabBar(
                      tabs: [for (final tab in AppTab.values) _tabs[tab]!],
                      currentIndex: _current.index,
                      onSelected: _onTabTapped,
                      itemKeys: [
                        for (final tab in AppTab.values) _tabKeys[tab]!,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    final tabs = TabFrame(child: _buildTabs());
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
            // Large text scrolls inside the warning, so the page under it stays
            // in view.
            constraints: BoxConstraints(maxHeight: media.size.height * 0.35),
            // Fixed pair (not theme tokens): 6.4:1 in both themes.
            decoration: BoxDecoration(
              color: const Color(0xFFB91C1C),
              borderRadius: BorderRadius.circular(AppRadius.control),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: const SingleChildScrollView(
              child: Text(
                "ParkiWell can't save anything on this device right now. Try "
                "restarting the app. If that doesn't help, contact us in "
                'Profile, under Help and about.',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                ),
              ),
            ),
          ),
        ),
        Expanded(
          // The warning already clears the status bar.
          child: MediaQuery(
            data: media.copyWith(padding: media.padding.copyWith(top: 0)),
            child: tabs,
          ),
        ),
      ],
    );
  }

  /// Every opened tab, with only the selected one painted. Hidden tabs keep
  /// their state, and their tickers stop.
  Widget _buildTabs() {
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final tab in AppTab.values)
          if (_openedTabs.contains(tab))
            _TabLayer(
              key: ValueKey<AppTab>(tab),
              progress: _tabFade,
              isCurrent: tab == _current,
              isLeaving: tab == _previous && tab != _current,
              movesForward: _tabTransitionMovesForward,
              child: PrimaryScrollController(
                controller: _scrolls[tab]!,
                child: _tabWidgets[tab]!,
              ),
            ),
      ],
    );
  }

  /// The same widget comes back on a tab change, so Flutter rebuilds none of the
  /// tabs. Theme and text size still reach them as inherited values.
  static const Map<AppTab, Widget> _tabWidgets = {
    AppTab.home: HomeScreen(),
    AppTab.health: ManageScreen(),
    AppTab.practice: RecoveryScreen(),
    AppTab.community: CommunityScreen(),
    AppTab.profile: ProfileScreen(),
  };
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
        final t = AppMotion.curve.transform(progress.value);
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
