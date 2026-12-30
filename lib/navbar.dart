import 'dart:async';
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
  final tutorialService = TutorialService();
  AppTab _current = AppTab.home;
  AppTab _previous = AppTab.home;
  bool _tabTransitionMovesForward = true;

  late final List<TutorialStep> _tutorialSteps;

  final GlobalKey _titleKey = GlobalKey();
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
    _lastSeenName = singleton.name;
    _lastSeenImage = singleton.image;
    _lastSeenPersistenceFailed = singleton.localPersistenceFailed;
    _tabFade.value = 1;
    singleton.addListener(_onSingletonPageChange);
    tutorialService.addListener(_onTourChange);
    _tutorialSteps = _buildTutorialSteps();
  }

  /// Counts finished tours. Home and Practice are keyed by it, so a scroll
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

  void _onTabTapped(int index) =>
      _select(AppTab.values[index], syncSingleton: true);

  void _switchTabForTutorial(AppTab tab) {
    if (!mounted) return;
    _select(tab, syncSingleton: true);
  }

  String _lastSeenName = '';
  String _lastSeenImage = '';
  bool _lastSeenPersistenceFailed = false;

  void _onSingletonPageChange() {
    if (!mounted) return;
    final target = singleton.page;
    if (target != _current) {
      _select(target, syncSingleton: false);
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
    return _current == AppTab.home ? _timeGreeting() : _tabs[_current]!.label;
  }

  /// The Home title. It holds no name, so it fits the bar at large text sizes.
  String _timeGreeting() => switch (DateTime.now().hour) {
    >= 5 && < 12 => 'Good morning',
    >= 12 && < 17 => 'Good afternoon',
    _ => 'Good evening',
  };

  void _select(AppTab tab, {required bool syncSingleton}) {
    if (tab == _current) return;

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

  void _popToNavbarRoot() {
    final navigator = Navigator.of(context);
    navigator.popUntil((route) => route.isFirst);
  }

  /// The guided tour. Every target is on a tab of this shell, so the
  /// overlay that wraps the shell can always spotlight it.
  List<TutorialStep> _buildTutorialSteps() {
    void showTab(AppTab tab) {
      _popToNavbarRoot();
      _switchTabForTutorial(tab);
    }

    return <TutorialStep>[
      TutorialStep(
        targetKey: _nextStepKey,
        title: "Today's activities",
        description:
            'Home shows your medication schedule and activities for today. '
            'You can record a dose from here.',
        onStepStarted: () => showTab(AppTab.home),
      ),
      TutorialStep(
        targetKey: _logSymptomKey,
        title: 'Log a symptom',
        description:
            'Record symptoms whenever you notice them. Select the symptom and '
            "its severity, and add a note if you'd like.",
        onStepStarted: () => showTab(AppTab.home),
      ),
      TutorialStep(
        targetKey: _addMedicationQuickActionKey,
        title: 'Add your medications',
        description:
            'Add your medications and their schedules here. You can also turn '
            'on reminders for scheduled doses.',
        onStepStarted: () {
          _popToNavbarRoot();
          singleton.openView(TabView.medications);
        },
      ),
      TutorialStep(
        targetKey: _planCardKey,
        title: 'Movement and speech exercises',
        description:
            'Browse guided exercises, try Motion Coach, review completed '
            'sessions, and set weekly goals.',
        onStepStarted: () => showTab(AppTab.practice),
      ),
      TutorialStep(
        targetKey: _settingsKey,
        title: 'Settings',
        description: singleton.isCloudConfigured && singleton.isGuest
            ? 'Set up reminders, manage your data, or replay this tour. You can '
                  'use ParkiWell without an account, or create one with Apple, '
                  'Google, or email to back up your records.'
            : 'Set up reminders, back up your data, or replay this tour.',
        actionLabel: 'Done',
        onStepStarted: () => showTab(AppTab.home),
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
            preferredSize: topBarLimit(context),
            child: _buildTopBar(colors),
          ),
          // Content dissolves under the title and runs behind the tab bar,
          // where the glass refracts it.
          body: FocusTraversalGroup(child: BelowTopBar(child: _buildBody())),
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
                  stops: solid ? const [0, 0.36, 1] : const [0, 0.42, 0.86, 1],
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
                    itemKeys: _navItemKeys,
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
                "ParkiWell can't save data on this device right now. Restart "
                'the app. If the problem continues, contact support.',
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
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return AnimatedSwitcher(
      duration: reduceMotion ? Duration.zero : AppMotion.standard,
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      // The outgoing title leaves at once so two titles never overlap.
      layoutBuilder: (currentChild, _) =>
          currentChild ?? const SizedBox.shrink(),
      child: AppTopBar(
        key: ValueKey<AppTab>(_current),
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
        ],
      ),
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
              child: _tabWidgets.putIfAbsent((
                tab: tab,
                tourRuns: _tourRuns,
              ), () => _buildTab(tab)),
            ),
      ],
    );
  }

  /// The tabs by what they are built from. The same widget comes back on a tab
  /// change, so Flutter rebuilds none of the tabs. Theme and text size still
  /// reach them as inherited values. Anything that [_buildTab] passes to a tab
  /// and that can change belongs in the key.
  final Map<({AppTab tab, int tourRuns}), Widget> _tabWidgets = {};

  Widget _buildTab(AppTab tab) => switch (tab) {
    AppTab.home => HomeScreen(
      key: ValueKey<String>('home-tab-$_tourRuns'),
      nextStepKey: _nextStepKey,
      logSymptomKey: _logSymptomKey,
      motionCoachKey: _motionCoachKey,
    ),
    AppTab.health => ManageScreen(
      logSymptomQuickActionKey: _logSymptomQuickActionKey,
      addMedicationQuickActionKey: _addMedicationQuickActionKey,
      medicationsToolCardKey: _medicationsToolCardKey,
    ),
    AppTab.practice => RecoveryScreen(
      key: PageStorageKey<String>('recovery-tab-$_tourRuns'),
      planCardKey: _planCardKey,
    ),
    AppTab.community => const CommunityScreen(),
    AppTab.profile => const ProfileScreen(),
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
