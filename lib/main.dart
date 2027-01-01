import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:parkiwell/legal/legal_update_screen.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/routes.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/utils/orientation_policy.dart';
import 'package:parkiwell/utils/orphaned_recording_sweep.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/screens/account_screen.dart';
import 'package:parkiwell/screens/onboarding_flow.dart';
import 'package:parkiwell/screens/splash_screen.dart';
import 'package:parkiwell/services/app_logger.dart';
import 'package:parkiwell/services/cloud_backend_service.dart';
import 'package:parkiwell/services/medication_reminder_service.dart';
import 'package:parkiwell/services/open_work.dart';
import 'package:parkiwell/config/environment.dart';
import 'package:parkiwell/widgets/accessibility_scope.dart';
import 'package:parkiwell/widgets/app_feedback.dart';
import 'package:parkiwell/widgets/app_shaders.dart';
import 'package:parkiwell/widgets/password_update_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:terminate_restart/terminate_restart.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Determine if running in production
  final bool isProduction = kReleaseMode || EnvironmentConfig.isProduction;

  // Initialize logger
  final logger = AppLogger();
  logger.init(isProduction: isProduction);
  logger.info(
    'App starting in ${isProduction ? "production" : "development"} mode',
  );

  // Initialize restart functionality
  TerminateRestart.instance.initialize();

  // Set preferred orientations
  await SystemChrome.setPreferredOrientations(appPreferredOrientations);

  // Initialize singleton services
  final singleton = Singleton();

  // Set up error handling for production
  if (isProduction) {
    FlutterError.onError = (details) {
      logger.fatal('Flutter error', details.exception, details.stack);
    };

    PlatformDispatcher.instance.onError = (error, stack) {
      logger.fatal('Platform error', error, stack);
      return true;
    };
  }

  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Nunito Sans',
    ], await rootBundle.loadString('assets/fonts/NunitoSans-OFL.txt'));
    yield LicenseEntryWithLineBreaks(const [
      'Kokoro-82M (Motion Coach voice)',
    ], await rootBundle.loadString('assets/motion/voice/Kokoro-LICENSE.txt'));
  });
  await AppShaders.load();

  runApp(MyApp(bootstrap: _bootstrap(singleton, logger, isProduction)));
}

/// Prepares what the first screen depends on, and completes when the app
/// knows which screen that is.
///
/// Records saved on this device decide the route within a few frames. Cloud
/// sync continues in the background. Only a signed-in person with nothing
/// saved here has to wait for it.
Future<void> _bootstrap(
  Singleton singleton,
  AppLogger logger,
  bool isProduction,
) async {
  // Reclaim any exercise recording stranded by a crash before it can
  // outlive the session that created it.
  unawaited(sweepOrphanedRecordings().catchError((_) => 0));

  final sync = _loadAccount(singleton, logger, isProduction);
  try {
    // A failure before the local data is ready ends the wait too.
    await Future.any([singleton.localReady, sync]);
    final prefs = await SharedPreferences.getInstance();
    if (!singleton.hasProfile && prefs.containsKey('userID')) await sync;
    singleton.firstTime = !singleton.hasProfile;
  } catch (error, stackTrace) {
    logger.fatal('Critical initialization error', error, stackTrace);
  }
}

/// Connects the cloud session and refreshes the profile from it.
Future<void> _loadAccount(
  Singleton singleton,
  AppLogger logger,
  bool isProduction,
) async {
  try {
    await singleton.initialize(isProduction: isProduction);
    final prefs = await SharedPreferences.getInstance();
    if (!prefs.containsKey('userID')) return;
    final loaded = singleton.isAccountFresh || await singleton.loadUser();
    // Discard the stored ID only when the cloud definitively said the
    // profile row is absent. A transient failure at launch must not send a
    // real person back to setup.
    if (!loaded &&
        !singleton.hasProfile &&
        singleton.isCloudConnected &&
        singleton.profileConfirmedAbsent) {
      await prefs.remove('userID');
      logger.info('Stale user ID cleared');
    }
  } catch (error, stackTrace) {
    logger.error('Error loading user', error, stackTrace);
  }
}

class MyApp extends StatefulWidget {
  const MyApp({super.key, this.bootstrap});

  /// Startup work (cloud init, user load) running concurrently with the
  /// first frame. Null means there is nothing to wait for.
  final Future<void>? bootstrap;

  @override
  State<MyApp> createState() => _MyAppState();
}

enum AppScreen { splash, onboarding, legalUpdate, home }

class _MyAppState extends State<MyApp> {
  final singleton = Singleton();
  final _reminders = MedicationReminderService();
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _openRoutes = OpenWork.shared.observer();
  StreamSubscription<void>? _passwordRecoverySubscription;
  bool _passwordDialogVisible = false;
  AppScreen _currentScreen = AppScreen.splash;

  /// Cap on how long the splash may hold for a signed-in person with no
  /// saved records. Past this the app continues without them.
  static const Duration _bootstrapTimeout = Duration(seconds: 8);

  @override
  void initState() {
    super.initState();
    _lastColorMode = singleton.colorMode;
    _lastExplicitTheme = singleton.hasExplicitTheme;
    singleton.addListener(_onSingletonChange);
    _passwordRecoverySubscription = singleton.passwordRecoveryEvents.listen(
      (_) => _showPasswordRecovery(),
    );
    singleton.accountLink.addListener(_onAccountLink);
    _reminders.opened.addListener(_onReminderOpened);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (singleton.isPasswordRecoveryPending) _showPasswordRecovery();
    });
    _awaitBootstrap();
  }

  Future<void> _awaitBootstrap() async {
    final bootstrap = widget.bootstrap;
    if (bootstrap != null) {
      try {
        await bootstrap.timeout(_bootstrapTimeout);
      } on TimeoutException {
        AppLogger().warning(
          'Startup sync timed out; continuing with local data',
        );
      } catch (_) {
        // Bootstrap errors are already logged at the source.
      }
    }
    if (!mounted) return;
    _leaveSplash();
  }

  @override
  void dispose() {
    singleton.removeListener(_onSingletonChange);
    _passwordRecoverySubscription?.cancel();
    singleton.accountLink.removeListener(_onAccountLink);
    _reminders.opened.removeListener(_onReminderOpened);
    super.dispose();
  }

  Future<void> _showPasswordRecovery() async {
    if (_passwordDialogVisible) return;
    final dialogContext = _navigatorKey.currentContext;
    if (dialogContext == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showPasswordRecovery();
      });
      return;
    }

    _passwordDialogVisible = true;
    final updated = await showPasswordUpdateDialog(dialogContext);
    _passwordDialogVisible = false;
    await singleton.endPasswordRecovery();
    if (updated != true || !mounted) return;

    final messengerContext = _navigatorKey.currentContext;
    if (messengerContext == null || !messengerContext.mounted) return;
    showAppMessage(messengerContext, 'Your password has been updated.');
  }

  /// Shows Home after a tap on a reminder, because the dose can be recorded
  /// there. Something the person has not finished stays as it is.
  void _onReminderOpened() {
    if (_currentScreen != AppScreen.home || OpenWork.shared.isOpen) return;
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    singleton.setPage(AppTab.home);
  }

  /// Opens the account screen for a link from an email that arrives while no
  /// account screen is open. Setup does this itself.
  Future<void> _onAccountLink() async {
    // The store answers a link for the member of this device in this round.
    await Future<void>.value();
    if (!mounted) return;
    final link = singleton.accountLink.value;
    final navigator = _navigatorKey.currentState;
    if (link == null ||
        navigator == null ||
        AccountScreen.isOpen ||
        _currentScreen != AppScreen.home) {
      return;
    }
    if (link is ExpiredLink && singleton.hasFullAccount) {
      CloudBackendService().clearAccountLink();
      showAppMessage(
        navigator.context,
        'This link has expired. Request a new one.',
      );
      return;
    }
    final signedIn = await navigator.push<bool>(
      MaterialPageRoute(
        builder: (_) => AccountScreen(startInSignIn: link is ExpiredLink),
      ),
    );
    if (signedIn == true && navigator.mounted) {
      showAppMessage(navigator.context, "You're signed in.");
    }
  }

  int _lastColorMode = 0;
  bool _lastExplicitTheme = false;

  void _onSingletonChange() {
    if (!mounted) return;
    // The root build only depends on colorMode (theme) and the sign-out
    // transition; skipping every other notification keeps the whole app
    // from rebuilding on unrelated state changes.
    final colorModeChanged =
        singleton.colorMode != _lastColorMode ||
        singleton.hasExplicitTheme != _lastExplicitTheme;
    final needsOnboarding =
        singleton.firstTime &&
        (_currentScreen == AppScreen.home ||
            _currentScreen == AppScreen.legalUpdate);
    if (!colorModeChanged && !needsOnboarding) return;
    setState(() {
      _lastColorMode = singleton.colorMode;
      _lastExplicitTheme = singleton.hasExplicitTheme;
      // Sign-out clears the session and flips firstTime back on; return the
      // user to the onboarding entry instead of leaving a stale Navbar.
      if (needsOnboarding) {
        _currentScreen = AppScreen.onboarding;
      }
    });
  }

  void _leaveSplash() {
    if (_currentScreen != AppScreen.splash) return;
    setState(() {
      _currentScreen = singleton.firstTime
          ? AppScreen.onboarding
          : LegalUpdateScreen.isNeeded
          ? AppScreen.legalUpdate
          : AppScreen.home;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _onAccountLink());
  }

  void _onOnboardingComplete() {
    if (mounted) {
      setState(() {
        _currentScreen = AppScreen.home;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _onAccountLink());
    }
  }

  @override
  Widget build(BuildContext context) {
    // Update system UI overlay style based on theme
    SystemChrome.setSystemUIOverlayStyle(
      singleton.colorMode == 0
          ? SystemUiOverlayStyle.dark.copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: AppTheme.lightColors.navBackground,
            )
          : SystemUiOverlayStyle.light.copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: AppTheme.darkColors.navBackground,
            ),
    );

    final Widget home = switch (_currentScreen) {
      AppScreen.splash => const SplashScreen(),
      AppScreen.onboarding => OnboardingFlowScreen(
        onComplete: _onOnboardingComplete,
      ),
      AppScreen.legalUpdate => LegalUpdateScreen(
        onComplete: _onOnboardingComplete,
      ),
      AppScreen.home => const Navbar(),
    };

    return MaterialApp(
      navigatorKey: _navigatorKey,
      navigatorObservers: [_openRoutes],
      title: 'ParkiWell',
      routes: namedRoutes,
      onGenerateRoute: onGenerateAppRoute,
      builder: (context, child) => AccessibilityScope(child: child!),
      home: Builder(
        builder: (context) => AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 420),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: KeyedSubtree(
            key: ValueKey<AppScreen>(_currentScreen),
            child: home,
          ),
        ),
      ),
      theme: AppTheme.lightTheme(),
      darkTheme: AppTheme.darkTheme(),
      highContrastTheme: AppTheme.highContrastLightTheme(),
      highContrastDarkTheme: AppTheme.highContrastDarkTheme(),
      themeMode: !singleton.hasExplicitTheme
          ? ThemeMode.system
          : (singleton.colorMode == 0 ? ThemeMode.light : ThemeMode.dark),
      debugShowCheckedModeBanner: false,
    );
  }
}
