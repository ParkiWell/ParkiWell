import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:parkiwell/Main/profile.dart';
import 'package:parkiwell/config/backend_config.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/main.dart';
import 'package:parkiwell/screens/account_screen.dart';
import 'package:parkiwell/screens/onboarding_flow.dart';
import 'package:parkiwell/services/cloud_backend_service.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_text_scaler.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/app_page.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Accounts and the links from their emails, through the account screen and a
/// fake server.
///
/// Run with the backend settings, because a build without them has no accounts:
///   flutter test test/account_link_test.dart
///     --dart-define=BACKEND_PROVIDER=supabase
///     --dart-define=SUPABASE_URL=https://example.supabase.co
///     --dart-define=SUPABASE_ANON_KEY=placeholder
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!BackendConfig.isCloudBackendEnabled) {
    test('account links', () {}, skip: 'Needs the backend settings.');
    return;
  }

  final acceptance = LegalAcceptance.shared;
  final requests = <http.Request>[];
  late final Singleton singleton;
  var server = _Server();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final keychain = <String, String>{};
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        final arguments = call.arguments as Map;
        final key = arguments['key'] as String?;
        switch (call.method) {
          case 'write':
            keychain[key!] = arguments['value'] as String;
          case 'delete':
            keychain.remove(key);
          case 'read':
            return keychain[key];
          case 'containsKey':
            return keychain.containsKey(key);
        }
        return null;
      },
    );
    // Without a handler these calls never answer.
    messenger.setMockMethodCallHandler(
      const MethodChannel('flutter_timezone'),
      (_) async => 'America/New_York',
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (_) async => null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (_) async => true,
    );
    await Supabase.initialize(
      url: BackendConfig.supabaseUrl,
      publishableKey: BackendConfig.supabaseAnonKey,
      httpClient: MockClient((request) async {
        requests.add(request);
        final (status, body) = server.answer(request);
        return http.Response(
          jsonEncode(body),
          status,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
      authOptions: FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: const EmptyLocalStorage(),
        pkceAsyncStorage: _MemoryStorage(),
      ),
    );
    singleton = Singleton();
    await singleton.initialize();
  });

  setUp(() {
    server = _Server();
    requests.clear();
  });

  /// Lets requests and animations finish.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 14; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// The store outlives a test and saves one change after the other. A save
  /// that began in the clock of one test never ends for the next one, so the
  /// last save of each test runs outside that clock.
  void accountTest(String description, WidgetTesterCallback body) =>
      testWidgets(description, (tester) async {
        try {
          await body(tester);
        } finally {
          await tester.pumpWidget(const SizedBox());
          await settle(tester);
          final saved = Zone.root.run(
            () =>
                singleton.saveLog('09:00, 21 December 2026', 'Tremor', 'Mild'),
          );
          await settle(tester);
          await tester.runAsync(() => saved);
        }
      });

  /// A person with one record who uses the app without an account.
  Future<void> beGuest(WidgetTester tester, {bool agreed = false}) =>
      tester.runAsync(() async {
        singleton.log.clear();
        await singleton.createLocalOnlyUser(displayName: 'Mags');
        await singleton.saveLog('09:00, 20 December 2026', 'Tremor', 'Mild');
        await acceptance.acceptTerms();
        if (agreed) await acceptance.consentToHealthData();
      });

  Future<void> show(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(402, 1500),
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: AppTextScaler(TextScaler.linear(textScale))),
          child: child!,
        ),
        home: home,
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pump();
    await tester.tap(find.text(text).last);
    await settle(tester);
  }

  Future<void> submit(WidgetTester tester, String action) async {
    await tester.enterText(find.byType(TextField).first, 'ada@example.com');
    await tester.enterText(find.byType(TextField).last, 'long enough');
    // The title of the page can have the same words.
    final button = find.widgetWithText(ModernButton, action);
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await settle(tester);
  }

  /// What the app sees when a link from an email has signed someone in.
  Future<void> openVerifiedLink(WidgetTester tester) async {
    await tester.runAsync(
      () => Supabase.instance.client.auth.signInWithPassword(
        email: 'ada@example.com',
        password: 'long enough',
      ),
    );
    await settle(tester);
  }

  Future<void> openExpiredLink(WidgetTester tester) async {
    await tester.runAsync(() async {
      // This is what the client does with a return link that carries an error.
      // ignore: invalid_use_of_internal_member
      Supabase.instance.client.auth.notifyException(
        const AuthException(
          'Email link is invalid or has expired',
          code: 'access_denied',
          statusCode: 'otp_expired',
        ),
        StackTrace.current,
      );
    });
    await settle(tester);
  }

  void expectGuest() {
    expect(singleton.isGuest, isTrue);
    expect(singleton.hasFullAccount, isFalse);
    expect(Supabase.instance.client.auth.currentSession, isNull);
    expect(singleton.log, hasLength(1));
  }

  accountTest('a sign-up looks the same for a new address and a used one', (
    tester,
  ) async {
    final panels = <String>[];
    for (final (status, body) in [
      (200, _user(identities: [_identity])),
      (200, _user(identities: [])),
      (422, {'error_code': 'user_already_exists', 'message': 'x'}),
    ]) {
      await beGuest(tester, agreed: true);
      server.signUp = (status, body);
      await show(tester, AccountScreen(key: UniqueKey()));
      await submit(tester, 'Create account');
      panels.add(
        tester
            .widgetList<Text>(find.byType(Text))
            .map((text) => text.data)
            .join('\n'),
      );
    }
    expect(panels.toSet(), hasLength(1));
    expect(panels.first, contains('Check your email'));
    expect(panels.first, contains('If you already have an account with this'));

    await tap(tester, 'Send the email again');
    expect(find.textContaining('still needs to be confirmed'), findsOneWidget);

    await tap(tester, 'Reset your password');
    expect(find.text('Send reset link'), findsOneWidget);
    await tester.tapAt(const Offset(200, 20));
    await settle(tester);

    await tap(tester, 'Sign in');
    expect(find.widgetWithText(AppTopBar, 'Sign in'), findsOneWidget);
    expect(find.text('ada@example.com'), findsOneWidget);
  });

  accountTest('a link finishes the sign-up in every state of the screen', (
    tester,
  ) async {
    await beGuest(tester, agreed: true);
    server.userRows = [];
    await show(tester, AccountScreen(onComplete: () {}));
    await submit(tester, 'Create account');
    await tap(tester, 'Sign in');
    expect(find.text('Check your email'), findsNothing);

    await openVerifiedLink(tester);
    expect(singleton.hasFullAccount, isTrue);
    expect(singleton.isGuest, isFalse);
    expect(singleton.name, 'Mags');
  });

  accountTest('a link waits for the consent, and leaving ends its session', (
    tester,
  ) async {
    await beGuest(tester);
    await show(tester, AccountScreen(onComplete: () {}));
    await openVerifiedLink(tester);
    expect(find.text('One more step'), findsOneWidget);
    expect(singleton.isGuest, isTrue);
    expect(singleton.hasFullAccount, isFalse);

    await show(tester, const Scaffold(body: ProfileScreen()));
    expectGuest();
    expect(find.text('Account'), findsNothing);

    await show(tester, AccountScreen(onComplete: () {}));
    await openVerifiedLink(tester);
    await tap(
      tester,
      'I consent to ParkiWell storing and using my health data as described '
      'here.',
    );
    await tap(tester, 'Agree and continue');
    expect(singleton.hasFullAccount, isTrue);
    expect(acceptance.hasHealthConsent, isTrue);
  });

  accountTest('a link opens the account screen from anywhere in the app', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(402, 1500);
    addTearDown(tester.view.reset);
    await beGuest(tester);
    await tester.runAsync(
      () async => (await SharedPreferences.getInstance()).setBool(
        'parkiwell_main_tutorial_completed_v1',
        true,
      ),
    );
    await tester.pumpWidget(MyApp(bootstrap: Future<void>.value()));
    await settle(tester);
    expect(find.byType(AccountScreen), findsNothing);

    await openVerifiedLink(tester);
    expect(find.byType(AccountScreen), findsOneWidget);
    expect(find.text('One more step'), findsOneWidget);
    await tester.tap(find.byTooltip('Back').last);
    await settle(tester);
    expect(find.byType(AccountScreen), findsNothing);
    expectGuest();

    await openExpiredLink(tester);
    expect(find.byType(AccountScreen), findsOneWidget);
    expect(find.text('This link has expired'), findsOneWidget);
  });

  accountTest('a link during setup keeps the answers', (tester) async {
    await beGuest(tester, agreed: true);
    server.userRows = [];
    singleton.name = '[Name]';
    await show(tester, OnboardingFlowScreen(onComplete: () {}));
    await settle(tester);
    await settle(tester);
    await tap(tester, 'Get started');
    await tap(tester, 'Continue');
    await tester.enterText(find.byType(TextField), 'Ada');
    await openVerifiedLink(tester);
    await settle(tester);
    expect(singleton.hasFullAccount, isTrue);
    expect(singleton.name, 'Ada');
    expect(find.text("You're all set, Ada."), findsOneWidget);
  });

  accountTest('a returning person has no goals that nobody chose', (
    tester,
  ) async {
    await beGuest(tester, agreed: true);
    singleton.weeklySpeechExerciseGoal = 4;
    singleton.weeklyPhysicalExerciseGoal = 4;
    var done = false;
    await show(tester, OnboardingFlowScreen(onComplete: () => done = true));
    await settle(tester);
    await settle(tester);
    await tap(tester, 'I already have an account');
    await submit(tester, 'Sign in');
    await settle(tester);
    expect(done, isTrue);
    expect(singleton.weeklySpeechExerciseGoal, 0);
    expect(singleton.weeklyPhysicalExerciseGoal, 0);
    expect(
      CareFocusStore.shared.asksAgain,
      isTrue,
      reason: 'Home asks for the priorities and the goals again.',
    );
  });

  accountTest('an expired link says so and leads to a new one', (tester) async {
    await beGuest(tester);
    await show(tester, const AccountScreen());
    await openExpiredLink(tester);
    expect(find.text('This link has expired'), findsOneWidget);

    await tap(tester, 'Send a new confirmation link');
    await tester.enterText(find.byType(TextField).last, 'ada@example.com');
    await tap(tester, 'Send a new link');
    expect(requests.map((r) => r.url.path), contains('/auth/v1/resend'));
    await tap(tester, 'Back to sign-in');
    expect(find.text('This link has expired'), findsNothing);
  });

  accountTest('an address that is not verified yet can get the email again', (
    tester,
  ) async {
    await beGuest(tester, agreed: true);
    server.signIn = (
      400,
      {'error_code': 'email_not_confirmed', 'message': 'x'},
    );
    await show(tester, const AccountScreen(startInSignIn: true));
    await submit(tester, 'Sign in');
    expect(find.text('Check your email'), findsOneWidget);
    await tap(tester, 'Send the email again');
    expect(requests.map((r) => r.url.path), contains('/auth/v1/resend'));
    await tap(tester, 'Back to sign-in');
    expect(find.text('ada@example.com'), findsOneWidget);
  });

  accountTest('a refused address is explained at its field', (tester) async {
    await beGuest(tester, agreed: true);
    server.signUp = (
      400,
      {'error_code': 'email_address_invalid', 'message': 'x'},
    );
    await show(tester, const AccountScreen());
    await submit(tester, 'Create account');
    expect(
      find.descendant(
        of: find.byType(TextField).first,
        matching: find.textContaining("This email address can't be used."),
      ),
      findsOneWidget,
    );
  });

  accountTest('Google keeps the name of an existing account', (tester) async {
    await beGuest(tester, agreed: true);
    server.provider = 'google';
    await show(tester, AccountScreen(onComplete: () {}));
    // The Google page returns with a session.
    await tester.tap(find.text('Sign up with Google'));
    await tester.pump();
    await openVerifiedLink(tester);
    expect(singleton.hasFullAccount, isTrue);
    expect(singleton.name, 'Maggie');
    final saved = requests.lastWhere(
      (r) => r.url.path == '/rest/v1/users' && r.method == 'POST',
    );
    expect(saved.body, contains('Maggie'));
  });

  accountTest('a member signs in again by link, and nobody else does', (
    tester,
  ) async {
    await beGuest(tester, agreed: true);
    await show(tester, AccountScreen(onComplete: () {}));
    await submit(tester, 'Create account');
    await openVerifiedLink(tester);
    expect(singleton.hasFullAccount, isTrue);

    // The backup is paused. The link belongs to someone else.
    await tester.runAsync(CloudBackendService().endSessionOnDevice);
    server.userId = '00000000-0000-0000-0000-000000000002';
    server.email = 'grace@example.com';
    final records = singleton.log.length;
    var completed = 0;
    await show(
      tester,
      AccountScreen(key: UniqueKey(), onComplete: () => completed += 1),
    );
    await openVerifiedLink(tester);
    expect(
      find.text('This device has records from another account'),
      findsOneWidget,
    );
    expect(singleton.hasFullAccount, isFalse);
    expect(singleton.email, 'ada@example.com');
    expect(singleton.log, hasLength(records));

    server.userId = _userId;
    server.email = 'ada@example.com';
    await openVerifiedLink(tester);
    expect(singleton.hasFullAccount, isTrue);
    expect(completed, 1);
  });

  accountTest('a profile that was not saved leaves a guest a guest', (
    tester,
  ) async {
    await beGuest(tester);
    server.savesProfiles = false;
    await show(tester, const AccountScreen(startInSignIn: true));
    await tap(
      tester,
      'I consent to ParkiWell storing and using my health data as described '
      'here.',
    );
    await tap(tester, 'Agree and continue');
    await submit(tester, 'Sign in');
    expect(find.text("Couldn't finish signing you in"), findsOneWidget);
    expectGuest();
    expect(acceptance.hasHealthConsent, isFalse);
  });

  accountTest('the password label stays in view above the keyboard', (
    tester,
  ) async {
    await beGuest(tester, agreed: true);
    for (final (size, scale) in [
      (const Size(375, 667), 1.0),
      (const Size(402, 874), 2.0),
    ]) {
      for (final signIn in [true, false]) {
        await show(
          tester,
          AccountScreen(key: UniqueKey(), startInSignIn: signIn),
          size: size,
          textScale: scale,
        );
        await tester.showKeyboard(find.byType(TextField).last);
        tester.view.viewInsets = const FakeViewPadding(bottom: 291);
        await settle(tester);
        final reason = '$size at $scale, sign in: $signIn';
        final view = tester.getRect(find.byType(PageScroll));
        final label = tester.getRect(find.text('Password'));
        final field = tester.getRect(find.byType(EditableText).last);
        expect(label.top, greaterThanOrEqualTo(view.top), reason: reason);
        expect(field.bottom, lessThan(size.height - 291), reason: reason);
        tester.view.viewInsets = FakeViewPadding.zero;
      }
    }
  });
}

const _userId = '00000000-0000-0000-0000-000000000001';

/// The way to sign in that the service creates with a new account.
const _identity = {
  'id': _userId,
  'identity_id': _userId,
  'user_id': _userId,
  'identity_data': <String, Object?>{},
  'provider': 'email',
  'created_at': '2026-12-01T00:00:00Z',
  'last_sign_in_at': '2026-12-01T00:00:00Z',
};

class _Server {
  (int, Object) signUp = (200, _user(identities: []));

  /// Null signs the person in.
  (int, Object)? signIn;
  List<Object> userRows = [
    {'id': _userId, 'name': 'Maggie', 'email': 'ada@example.com'},
  ];
  bool savesProfiles = true;
  String provider = 'email';
  String userId = _userId;
  String email = 'ada@example.com';

  (int, Object) answer(http.Request request) => switch (request.url.path) {
    '/auth/v1/signup' => signUp,
    '/auth/v1/token' => signIn ?? (200, _session(this)),
    '/auth/v1/user' => (200, _user(server: this)),
    '/auth/v1/resend' || '/auth/v1/recover' => (200, <String, Object?>{}),
    '/rest/v1/users' when request.method == 'GET' => (200, userRows),
    '/rest/v1/users' when !savesProfiles => (400, {'message': 'refused'}),
    '/rest/v1/users' => (201, _saved(request)),
    '/rest/v1/rpc/get_my_motion_session_deletions' => (
      200,
      {'cutoff': null, 'deleted_ids': <Object>[]},
    ),
    '/rest/v1/rpc/apply_health_mutations' => (
      200,
      [
        for (final mutation
            in (jsonDecode(request.body) as Map).values.first as List)
          (mutation as Map)['mutation_id'],
      ],
    ),
    _ => (200, <Object>[]),
  };

  List<Object> _saved(http.Request request) {
    final row = jsonDecode(request.body);
    return userRows = [
      if (row is List) ...row.cast<Object>() else row as Object,
    ];
  }
}

Map<String, Object?> _user({List<Object?>? identities, _Server? server}) => {
  'id': server?.userId ?? _userId,
  'aud': 'authenticated',
  'role': 'authenticated',
  'email': server?.email ?? 'ada@example.com',
  'is_anonymous': false,
  'app_metadata': {'provider': server?.provider ?? 'email'},
  'user_metadata': {'full_name': 'Ada Lovelace'},
  'created_at': '2026-12-01T00:00:00Z',
  'identities': ?identities,
};

Map<String, Object?> _session(_Server server) {
  final expiry =
      DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch ~/
      1000;
  String part(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return {
    'access_token':
        '${part({'alg': 'HS256', 'typ': 'JWT'})}.'
        '${part({'sub': server.userId, 'exp': expiry})}.c2lnbmF0dXJl',
    'refresh_token': 'refresh',
    'token_type': 'bearer',
    'expires_in': 86400,
    'expires_at': expiry,
    'user': _user(server: server),
  };
}

class _MemoryStorage extends GotrueAsyncStorage {
  final _values = <String, String>{};

  @override
  Future<String?> getItem({required String key}) async => _values[key];
  @override
  Future<void> removeItem({required String key}) async => _values.remove(key);
  @override
  Future<void> setItem({required String key, required String value}) async =>
      _values[key] = value;
}
