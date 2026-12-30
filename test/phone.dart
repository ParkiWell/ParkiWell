import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/routes.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/accessibility_scope.dart';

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

/// Lets [time] pass at 60 frames a second, as on a phone.
Future<void> passTime(WidgetTester tester, Duration time) async {
  for (var left = time.inMilliseconds; left > 0; left -= 16) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}
