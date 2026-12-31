import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/routes.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/accessibility_scope.dart';
import 'package:parkiwell/widgets/adaptive_layout.dart';

/// The largest text size of a phone.
const double largestText = 3.12;

/// The smallest phone, which is also what Display Zoom makes of a small one.
const Size smallPhone = Size(320, 568);
const Size usualPhone = Size(402, 874);

/// Shows [home] in the app as `main.dart` builds it, on a phone with these
/// settings.
Future<void> pumpOnPhone(
  WidgetTester tester,
  Widget home, {
  Size size = usualPhone,
  double textScale = 1,
  double keyboard = 0,
  bool boldText = false,
  bool reduceMotion = false,
  bool highContrast = false,
  bool dark = false,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1
    ..padding = const FakeViewPadding(top: 20)
    ..viewPadding = const FakeViewPadding(top: 20)
    ..viewInsets = FakeViewPadding(bottom: keyboard);
  addTearDown(tester.view.reset);
  tester.platformDispatcher
    ..textScaleFactorTestValue = textScale
    ..accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
      boldText: boldText,
      reduceMotion: reduceMotion,
      highContrast: highContrast,
    );
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme(),
      darkTheme: AppTheme.darkTheme(),
      highContrastTheme: AppTheme.highContrastLightTheme(),
      highContrastDarkTheme: AppTheme.highContrastDarkTheme(),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      onGenerateRoute: onGenerateAppRoute,
      builder: (context, child) => AccessibilityScope(child: child!),
      home: home,
    ),
  );
  await tester.pump();
}

/// Runs in real time until [done], up to five seconds.
///
/// The mutation journal and the encrypted cache are shared by all tests, so
/// their work cannot run on the fake clock of one test. Timers started after a
/// save are real for the same reason.
Future<void> waitUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 250 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(done(), isTrue, reason: 'The expected change must arrive.');
}

/// Waits until nothing is being saved any more.
///
/// One save can start the next, but nothing real lies between the two. A few
/// quiet turns in a row are therefore the end, on a slow machine as well.
Future<void> waitForSaves(WidgetTester tester) async {
  var quiet = 0;
  await waitUntil(tester, () {
    quiet = Singleton().isSaving ? 0 : quiet + 1;
    return quiet > 3;
  });
}

/// Taps something that saves, or that opens a question whose answer saves.
///
/// The store chains its writes across tests. A save on the clock of one test
/// would leave a link behind that no other test can wait for. For the same
/// reason `Singleton()` is first called in `setUp`.
Future<void> tapLive(WidgetTester tester, Finder finder) async {
  await tester.runAsync(() => tester.tap(finder));
  await waitForSaves(tester);
}

/// [tapLive], and then lets every animation end.
Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  await tapLive(tester, finder);
  await tester.pumpAndSettle();
  // A message that the tap closed is told so on the real clock.
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pumpAndSettle();
}

/// Lets [time] pass on the real clock, for a timer that started after a save.
Future<void> waitInRealTime(WidgetTester tester, Duration time) async {
  await tester.runAsync(() => Future<void>.delayed(time));
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// Lets [time] pass at 60 frames a second, as on a phone.
Future<void> passTime(WidgetTester tester, Duration time) async {
  for (var left = time.inMilliseconds; left > 0; left -= 16) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// Finds the line of a row that holds exactly these [facts].
Finder findFacts(List<String> facts) => find.byWidgetPredicate(
  (widget) =>
      widget is FactsLine &&
      listEquals([for (final (_, text) in widget.facts) text], facts),
  description: 'facts "${facts.join('", "')}"',
);
