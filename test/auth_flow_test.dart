import 'dart:io' show SocketException;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/config/backend_config.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/routes.dart';
import 'package:parkiwell/screens/account_screen.dart';
import 'package:parkiwell/screens/password_reset_sheet.dart';
import 'package:parkiwell/services/auth_failure.dart';
import 'package:parkiwell/services/auth_message.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_text_scaler.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/app_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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
  testWidgets(
    'without an account service the screen explains itself',
    (tester) async {
      await pumpAccount(tester);

      expect(find.text('Create an account'), findsOneWidget);
      expect(find.text("Accounts aren't available"), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Sign up with Google'), findsNothing);
    },
    skip: BackendConfig.isCloudBackendEnabled,
  );

  testWidgets(
    'a person can switch between creating and signing in',
    (tester) async {
      await pumpAccount(tester, signIn: true);
      expect(find.widgetWithText(AppTopBar, 'Sign in'), findsOneWidget);

      await tester.tap(find.text('Create an account instead'));
      await tester.pump();
      expect(find.text('Create an account'), findsOneWidget);

      await tester.tap(find.text('I already have an account'));
      await tester.pump();
      expect(find.widgetWithText(AppTopBar, 'Sign in'), findsOneWidget);
    },
    skip: BackendConfig.isCloudBackendEnabled,
  );

  testWidgets(
    'Forgot password opens the reset with the address already typed',
    (tester) async {
      await LegalAcceptance.shared.acceptTerms();
      await LegalAcceptance.shared.consentToHealthData();
      addTearDown(LegalAcceptance.shared.clear);
      await tester.binding.setSurfaceSize(const Size(402, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await pumpAccount(tester, signIn: true);

      await tester.enterText(find.byType(TextField).first, 'ada@example.com');
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      expect(find.text('Reset your password'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('ada@example.com'),
        ),
        findsOneWidget,
      );
    },
    // The form exists only in a build with the backend settings, as in CI.
    skip: !BackendConfig.isCloudBackendEnabled,
  );

  group('password reset', () {
    late List<String> sent;
    late AuthMessage? answer;
    String? returned;

    setUp(() {
      sent = [];
      answer = null;
      returned = null;
    });

    Future<void> open(
      WidgetTester tester, {
      String email = '',
      Size size = const Size(402, 874),
      double textScale = 1,
    }) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: AppTextScaler(TextScaler.linear(textScale))),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => returned = await showPasswordResetSheet(
                  context,
                  initialEmail: email,
                  send: (email) async {
                    sent.add(email);
                    return answer;
                  },
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    Future<void> send(WidgetTester tester) async {
      await tester.tap(find.text('Send reset link'));
      // The error vibration is two taps a moment apart.
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
    }

    testWidgets('asks for the address first and shows no error on opening', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('Reset your password'), findsOneWidget);
      expect(find.text('Enter your email address.'), findsNothing);

      await send(tester);
      expect(find.text('Enter your email address.'), findsOneWidget);
      expect(sent, isEmpty);

      await tester.enterText(find.byType(TextField), 'ada@example.com');
      await tester.pump();
      expect(find.text('Enter your email address.'), findsNothing);
      await send(tester);
      expect(sent, ['ada@example.com']);
      expect(find.text('Check your email'), findsOneWidget);

      await tester.tap(find.text('Back to sign-in'));
      await tester.pumpAndSettle();
      expect(returned, 'ada@example.com');
    });

    testWidgets('confirms an address that was already typed', (tester) async {
      await open(tester, email: 'ada@example.com');
      expect(find.text('ada@example.com'), findsOneWidget);
      await send(tester);
      expect(sent, ['ada@example.com']);
    });

    testWidgets('a failed request stays open with the address and the reason', (
      tester,
    ) async {
      answer = AuthMessage.emailNotSent(AuthFailure.rateLimited);
      await open(tester, email: 'ada@example.com');
      await send(tester);
      expect(
        find.text('Too many attempts. Wait a few minutes, then try again.'),
        findsOneWidget,
      );
      expect(find.text('ada@example.com'), findsOneWidget);
      expect(find.text('Check your email'), findsNothing);
    });

    testWidgets('the address stays in view above the keyboard', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 291);
      addTearDown(tester.view.reset);
      for (final scale in [1.0, 2.0]) {
        await tester.pumpWidget(const SizedBox());
        await open(tester, size: const Size(375, 667), textScale: scale);
        await tester.pumpAndSettle();
        final field = tester.getRect(find.byType(EditableText));
        expect(field.bottom, lessThan(667 - 291), reason: 'at $scale');
        expect(find.byType(EditableText).hitTestable(), findsOneWidget);
      }
    });

    testWidgets('fits a small phone at the largest text', (tester) async {
      await open(
        tester,
        email: 'a.very.long.address@example.com',
        size: const Size(320, 568),
        textScale: 3.1,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Send reset link').hitTestable(), findsOneWidget);
    });

    test('an unknown failure does not guess at the connection', () {
      expect(AuthMessage.emailNotSent(null).detail, isNot(contains('conn')));
      expect(
        AuthMessage.emailNotSent(AuthFailure.noConnection),
        same(AuthMessage.noConnection),
      );
    });
  });

  group('AuthFailure', () {
    test('a refused permission is never read as a cancellation', () {
      // The return link of a person who refused.
      expect(
        AuthFailure.of(
          const AuthException('The user denied access', code: 'access_denied'),
        ),
        AuthFailure.canceled,
      );
      for (final (Object error, AuthFailure failure) in [
        // The service refused, with the reason in the status.
        (
          const AuthException(
            'Signups not allowed',
            code: 'access_denied',
            statusCode: 'signup_disabled',
          ),
          AuthFailure.unknown,
        ),
        (
          const AuthException(
            'Email link is invalid or has expired',
            code: 'access_denied',
            statusCode: 'otp_expired',
          ),
          AuthFailure.expiredLink,
        ),
        (
          const AuthApiException(
            'Permission denied',
            statusCode: '403',
            code: 'no_authorization',
          ),
          AuthFailure.unknown,
        ),
        (
          const PostgrestException(
            message: 'permission denied for table users',
            code: '42501',
          ),
          AuthFailure.unknown,
        ),
        (
          Exception('The request was canceled: access denied'),
          AuthFailure.unknown,
        ),
      ]) {
        expect(AuthFailure.of(error), failure, reason: '$error');
      }
    });

    test('only a link that failed counts as an expired link', () {
      for (final (Object error, bool isLink) in [
        (
          const AuthException(
            'Email link is invalid or has expired',
            code: 'access_denied',
            statusCode: 'otp_expired',
          ),
          true,
        ),
        // The app did not ask for this link, or used it before.
        (const AuthException('Code verifier could not be found'), true),
        (const AuthApiException('x', code: 'flow_state_not_found'), true),
        // A person refused, or a session was not refreshed.
        (const AuthException('x', code: 'access_denied'), false),
        (AuthSessionMissingException(), false),
        (AuthRetryableFetchException(), false),
        (const AuthApiException('x', code: 'refresh_token_not_found'), false),
        (const SocketException('x'), false),
      ]) {
        expect(AuthFailure.isUnusableLink(error), isLink, reason: '$error');
      }
    });

    test('each error keeps its kind', () {
      for (final (Object error, AuthFailure failure) in [
        (
          const AuthApiException(
            'x',
            statusCode: '400',
            code: 'invalid_credentials',
          ),
          AuthFailure.wrongCredentials,
        ),
        (
          const AuthApiException('x', code: 'user_already_exists'),
          AuthFailure.emailInUse,
        ),
        (
          const AuthApiException('x', code: 'email_address_invalid'),
          AuthFailure.emailRefused,
        ),
        (
          const AuthApiException('x', code: 'email_not_confirmed'),
          AuthFailure.emailNotVerified,
        ),
        (
          const AuthApiException('x', code: 'over_email_send_rate_limit'),
          AuthFailure.rateLimited,
        ),
        (
          const AuthApiException('x', statusCode: '429'),
          AuthFailure.rateLimited,
        ),
        (
          AuthWeakPasswordException(
            message: 'x',
            statusCode: '422',
            reasons: const [],
          ),
          AuthFailure.weakPassword,
        ),
        (AuthRetryableFetchException(), AuthFailure.noConnection),
        // The server answered, so the connection is not the cause.
        (AuthRetryableFetchException(statusCode: '503'), AuthFailure.unknown),
        (const SocketException('x'), AuthFailure.noConnection),
      ]) {
        expect(AuthFailure.of(error), failure, reason: '$error');
      }
    });
  });

  group('account messages', () {
    test('every failure says what happened and what to do', () {
      for (final failure in AuthFailure.values) {
        for (final isSignUp in [true, false]) {
          final message = AuthMessage.of(failure, isSignUp: isSignUp);
          expect(message.title, isNotEmpty);
          expect(message.title, isNot(endsWith('.')));
          expect(message.detail, endsWith('.'));
        }
      }
      expect(
        AuthMessage.of(AuthFailure.wrongCredentials, isSignUp: false).title,
        'The email address or password is incorrect',
      );
      expect(
        AuthMessage.of(AuthFailure.unknown, isSignUp: true).title,
        "Couldn't create your account",
      );
    });

    test('a password that was not saved says what to do next', () {
      expect(
        passwordNotSaved(AuthFailure.samePassword),
        startsWith('This is your current password.'),
      );
      expect(
        passwordNotSaved(AuthFailure.expiredLink),
        contains('Request a new one'),
      );
      for (final failure in [null, ...AuthFailure.values]) {
        expect(passwordNotSaved(failure), endsWith('.'));
      }
    });
  });
}
