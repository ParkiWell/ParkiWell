import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/legal/legal_consent.dart';
import 'package:parkiwell/legal/legal_update_screen.dart';
import 'package:parkiwell/main.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/screens/onboarding_flow.dart';
import 'package:parkiwell/screens/splash_screen.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'parkiwell_main_tutorial_completed_v1': true,
    });
    Singleton().firstTime = true;
  });

  tearDown(() => Singleton().firstTime = true);

  testWidgets('a person with no profile goes to setup as soon as local data '
      'is ready', (tester) async {
    final gate = Completer<void>();
    await tester.pumpWidget(MyApp(bootstrap: gate.future));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(SplashScreen), findsOneWidget);

    gate.complete();
    await tester.pump();
    await tester.pump();
    // No minimum splash time: the next frame already holds setup.
    expect(find.byType(OnboardingFlowScreen), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a returning person agrees to new documents before Home', (
    tester,
  ) async {
    Singleton().firstTime = false;
    await LegalAcceptance.shared.clear();
    await tester.pumpWidget(MyApp(bootstrap: Future<void>.value()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LegalUpdateScreen), findsOneWidget);
    expect(find.byType(Navbar), findsNothing);

    await tester.tap(find.text('Agree and continue'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(LegalUpdateScreen), findsOneWidget);

    await tester.tap(find.text(TermsAgreement.text));
    await tester.pump();
    await tester.tap(find.text('Agree and continue'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(Navbar), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a returning person goes straight to Home', (tester) async {
    Singleton().firstTime = false;
    await LegalAcceptance.shared.acceptTerms();
    await tester.pumpWidget(MyApp(bootstrap: Future<void>.value()));
    await tester.pump();
    await tester.pump();

    expect(find.byType(Navbar), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the splash gives up on a stalled start after the timeout', (
    tester,
  ) async {
    await tester.pumpWidget(MyApp(bootstrap: Completer<void>().future));
    await tester.pump(const Duration(seconds: 7));
    expect(find.byType(SplashScreen), findsOneWidget);
    expect(find.text('Loading your records'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.byType(OnboardingFlowScreen), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });
}
