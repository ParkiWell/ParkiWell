import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/routes.dart';
import 'package:parkiwell/screens/account_screen.dart';
import 'package:parkiwell/services/auth_message.dart';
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

    expect(find.text('Create an account'), findsOneWidget);
    expect(find.text("Accounts aren't available"), findsOneWidget);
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
    expect(find.text('Create an account'), findsOneWidget);

    await tester.tap(find.text('I already have an account'));
    await tester.pump();
    expect(find.text('Welcome back'), findsOneWidget);
  });

  group('account messages', () {
    AuthMessage read(String error, {bool isSignUp = false}) =>
        AuthMessage.from(Exception(error), isSignUp: isSignUp);

    test('closing the sign-in is not an error', () {
      final message = read('access_denied');
      expect(message.title, 'Sign-in cancelled');
      expect(message.isCancellation, isTrue);
    });

    test('each failure says what happened', () {
      for (final (error, title) in [
        ('Invalid login credentials', 'Incorrect email or password'),
        ('User already registered', 'This email already has an account'),
        ('Email not confirmed', 'Verify your email address'),
        ('email rate limit exceeded', 'Too many attempts'),
        ('ClientException: Failed host lookup', "Couldn't connect"),
        ('Unexpected', "Couldn't sign you in"),
      ]) {
        final message = read(error);
        expect(message.title, title, reason: error);
        expect(message.detail, isNotEmpty);
        expect(message.isCancellation, isFalse);
      }
      expect(
        read('Unexpected', isSignUp: true).title,
        "Couldn't create your account",
      );
    });

    test('a password that was not saved never shows raw error text', () {
      for (final error in [
        null,
        'AuthException(message: boom, statusCode: 500)',
        'The password recovery link has expired. Request a new link.',
        'New password should be different from the old password.',
      ]) {
        expect(passwordUpdateMessage(error), isNot(contains('Exception')));
      }
      expect(
        passwordUpdateMessage(
          'New password should be different from the old password.',
        ),
        startsWith('This is your current password.'),
      );
    });
  });
}
