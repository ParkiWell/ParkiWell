import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/routes.dart';
import 'package:parkiwell/screens/account_screen.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final singleton = Singleton();
    singleton.firstTime = true;
    singleton.name = '[Name]';
    singleton.email = '[Email]';
  });

  Future<void> pumpAccount(WidgetTester tester, {bool signIn = false}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        routes: namedRoutes,
        home: AccountScreen(startInSignIn: signIn, onBack: () {}),
      ),
    );
    await tester.pump();
  }

  // The test build has no account service, which is also how a public
  // checkout runs. The screen must say so and must not offer a form that
  // cannot work.
  testWidgets('without an account service the screen explains itself', (
    tester,
  ) async {
    await pumpAccount(tester);

    expect(find.text('Create your account'), findsOneWidget);
    expect(find.text('Accounts are not available'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Sign up with Google'), findsNothing);
  });

  testWidgets('a person can switch between creating and signing in', (
    tester,
  ) async {
    await pumpAccount(tester, signIn: true);
    expect(find.text('Welcome back'), findsOneWidget);

    await tester.tap(find.text('Create an account instead'));
    await tester.pump();
    expect(find.text('Create your account'), findsOneWidget);

    await tester.tap(find.text('I already have an account'));
    await tester.pump();
    expect(find.text('Welcome back'), findsOneWidget);
  });
}
