import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, kIsWeb, visibleForTesting;
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/backend_config.dart';
import 'app_logger.dart';
import 'auth_failure.dart';
import 'secure_session_storage.dart';

/// Outcome of a server-side account deletion request.
enum AccountDeletionResult {
  /// Data and auth identity both removed.
  deleted,

  /// Data rows removed but the auth identity survived.
  partial,

  /// The server refused, and nothing was deleted.
  failed,

  /// The answer got lost. The server may still be working on it.
  unknown,

  /// The edge function is not deployed or unreachable; the caller may
  /// fall back to row-level deletion.
  unavailable,
}

/// A reply to a request for an AI summary. [text] is null when there is none,
/// and [isFinal] is false when asking again soon can help.
typedef MotionSummaryReply = ({String? text, bool isFinal});

/// The summary in a reply of the motion_summary function, or null when it may
/// not be shown.
///
/// A function that checks each statement against its measurement also names
/// the version of its rules. An earlier function only compared numbers, so its
/// text has no version and is left out.
String? checkedMotionSummary(Object? data) => switch (data) {
  {'summary': final String summary, 'version': final String _}
      when summary.isNotEmpty =>
    summary,
  _ => null,
};

class CloudAuthProfile {
  final String userId;
  final String? email;
  final String? fullName;
  final String? avatarUrl;

  const CloudAuthProfile({
    required this.userId,
    this.email,
    this.fullName,
    this.avatarUrl,
  });
}

/// What a link from an email brought to the app.
sealed class AccountLink {
  const AccountLink();
}

/// The link signed someone in. The app does not use the account of [profile]
/// before the person has finished on the account screen.
final class VerifiedLink extends AccountLink {
  final CloudAuthProfile profile;

  const VerifiedLink(this.profile);
}

/// The link is too old, was used before, or belongs to another device.
final class ExpiredLink extends AccountLink {
  const ExpiredLink();
}

class CloudBackendService {
  static final CloudBackendService _instance = CloudBackendService._internal();
  factory CloudBackendService() => _instance;

  CloudBackendService._internal();

  /// A service that is signed in through [client] already, for tests with a
  /// fake server.
  @visibleForTesting
  CloudBackendService.withClient(SupabaseClient client, String userId)
    : _client = client,
      _cloudUserId = userId,
      _initialized = true,
      _enabled = true;

  final AppLogger _logger = AppLogger();

  SupabaseClient? _client;
  bool _initialized = false;
  bool _enabled = false;
  String? _cloudUserId;
  String? _lastInitializationError;
  AuthFailure? _lastAuthFailure;
  Completer<CloudAuthProfile?>? _pendingGoogleSignIn;

  final ValueNotifier<AccountLink?> _accountLink = ValueNotifier(null);

  /// Sign-ins and sign-ups that wait for their answer.
  int _accountRequests = 0;
  final StreamController<void> _passwordRecoveryEvents =
      StreamController<void>.broadcast();

  /// The account for which a recovery link signed someone in.
  String? _recoveryUserId;
  // Lives for the whole app session alongside this singleton.
  // ignore: cancel_subscriptions
  StreamSubscription<AuthState>? _authStateSubscription;

  /// The last link from an email that nobody has answered. Null without one.
  ValueListenable<AccountLink?> get accountLink => _accountLink;
  Stream<void> get passwordRecoveryEvents => _passwordRecoveryEvents.stream;
  bool get isPasswordRecoveryPending => _recoveryUserId != null;

  void _ensureAuthStateListener() {
    if (_authStateSubscription != null || _client == null) return;
    _authStateSubscription = _client!.auth.onAuthStateChange.listen((event) {
      final isRequested = _accountRequests > 0;
      if (event.event == AuthChangeEvent.passwordRecovery) {
        final id = event.session?.user.id;
        _recoveryUserId = id;
        // The link has replaced the session, so the account in use has none
        // anymore.
        if (id != _cloudUserId) releaseAccount();
        _passwordRecoveryEvents.add(null);
        return;
      }
      if (event.event != AuthChangeEvent.signedIn) return;
      final user = event.session?.user;
      if (user == null || user.isAnonymous) return;
      // A request uses the account in its own answer.
      if (isRequested || (_enabled && _cloudUserId == user.id)) return;
      // The session now belongs to the account of the link.
      _cloudUserId = null;
      _enabled = false;
      _accountLink.value = VerifiedLink(_profileFromUser(user));
    }, onError: _onAuthStateError);
  }

  void _onAuthStateError(Object error, StackTrace stackTrace) {
    // A request reports its own failure.
    if (_accountRequests > 0) return;
    _logger.warning('The sign-in state reported an error', error, stackTrace);
    if (AuthFailure.isUnusableLink(error)) {
      _accountLink.value = const ExpiredLink();
    }
  }

  /// Starts to use the account that a [VerifiedLink] signed in to.
  void useVerifiedAccount(CloudAuthProfile profile) {
    _accountLink.value = null;
    _cloudUserId = profile.userId;
    _enabled = true;
    _lastInitializationError = null;
  }

  /// Stops using the account without ending the session, which belongs to a
  /// link of another account.
  void releaseAccount() {
    _cloudUserId = null;
    _enabled = false;
  }

  /// Ends a password recovery, with or without a new password. Returns the
  /// account that the link signed in to when nothing uses it, or null.
  CloudAuthProfile? endPasswordRecovery() {
    _recoveryUserId = null;
    final user = _client?.auth.currentUser;
    return user == null || user.id == _cloudUserId
        ? null
        : _profileFromUser(user);
  }

  /// The address with which the account in use signs in. It is not the contact
  /// address of the profile, which the person can change to any other.
  String? get signInAddress =>
      isEnabled ? _client!.auth.currentUser?.email : null;

  /// Forgets a link that the person has been told about.
  void clearAccountLink() => _accountLink.value = null;

  bool get isConfigured => BackendConfig.isCloudBackendEnabled;

  /// True only when the session belongs to a real, explicitly created
  /// account. Health data must never sync under an anonymous session: it is
  /// unconsented and unrecoverable after reinstall.
  bool get hasFullAccount =>
      isEnabled && (_client?.auth.currentUser?.isAnonymous == false);

  /// True while the session belongs to the account in use. A link from an
  /// email can replace the session at any time, and a request under another
  /// one must never leave this service.
  bool get isEnabled =>
      _enabled &&
      _cloudUserId != null &&
      _client?.auth.currentSession?.user.id == _cloudUserId;
  String? get cloudUserId => _cloudUserId;
  String? get lastInitializationError => _lastInitializationError;

  /// Why the last account request gave no result. Null after a success, and
  /// after a sign-in that the person canceled.
  AuthFailure? get lastAuthFailure => _lastAuthFailure;

  /// Keeps why an account request failed. A cancellation is no failure.
  void _noteAuthFailure(Object error) {
    final failure = AuthFailure.of(error);
    _lastAuthFailure = failure == AuthFailure.canceled ? null : failure;
  }

  String get statusDescription {
    if (!isConfigured) {
      return 'Cloud backend not configured';
    }
    if (isEnabled) {
      return 'Secure cloud sync connected';
    }
    if (_lastInitializationError != null) {
      return 'Cloud unavailable';
    }
    return 'Connecting...';
  }

  bool _isTransientError(Object error) {
    if (error is SocketException || error is TimeoutException) {
      return true;
    }

    if (error is PostgrestException) {
      final code = error.code ?? '';
      if (code.startsWith('08') ||
          code == '40001' ||
          code == '40P01' ||
          code == '53300' ||
          code == '57014') {
        return true;
      }
    }

    if (error is AuthRetryableFetchException) return true;
    if (error is HttpException || error is HandshakeException) return true;

    // Last resort for wrapped errors whose type we cannot see (the supabase
    // client rethrows some transport failures as plain ClientExceptions).
    // Safe only because every retried operation is an idempotent upsert.
    final message = error.toString().toLowerCase();
    return message.contains('timeout') ||
        message.contains('socketexception') ||
        message.contains('connection closed') ||
        message.contains('connection refused') ||
        message.contains('network is unreachable') ||
        message.contains('temporarily unavailable') ||
        message.contains('failed host lookup');
  }

  Future<T> _withRetry<T>(
    String operationName,
    Future<T> Function() operation, {
    int maxAttempts = 3,
  }) async {
    Object? lastError;
    final account = _cloudUserId;

    for (var attempt = 1; attempt <= maxAttempts; attempt += 1) {
      try {
        if (account != null && (_cloudUserId != account || !isEnabled)) {
          throw StateError('The account changed before $operationName');
        }
        return await operation();
      } catch (e, stackTrace) {
        lastError = e;

        final canRetry = attempt < maxAttempts && _isTransientError(e);
        if (!canRetry) {
          _logger.error(
            'Cloud $operationName failed (attempt $attempt/$maxAttempts)',
            e,
            stackTrace,
          );
          rethrow;
        }

        final delayMs = 250 * (1 << (attempt - 1));
        _logger.warning(
          'Cloud $operationName transient failure (attempt $attempt/$maxAttempts), retrying in ${delayMs}ms',
          e,
          stackTrace,
        );
        await Future<void>.delayed(Duration(milliseconds: delayMs));
      }
    }

    throw lastError ?? Exception('Cloud $operationName failed');
  }

  /// Connects to the backend.
  ///
  /// The iOS keychain outlives the app, so after a reinstall it can still hold
  /// the session of an earlier account. With [keepSession] false that session
  /// is dropped, and the person signs in to use the account again.
  Future<void> initialize({bool keepSession = true}) async {
    if (_initialized) return;
    _initialized = true;

    if (!isConfigured) {
      _lastInitializationError = 'Cloud backend not configured.';
      _logger.warning('Cloud backend is required but not configured.');
      return;
    }

    try {
      // If already initialized by another part of the app, reuse the client.
      _client = Supabase.instance.client;
      _ensureAuthStateListener();
      await _restoreAccountSession(keepSession: keepSession);
      _enabled = _cloudUserId != null;
      _logger.info(
        _enabled
            ? 'Cloud backend connected to existing Supabase client.'
            : 'Supabase client found, but no authenticated session was available.',
      );
      return;
    } catch (_) {
      // Fallthrough to explicit initialize.
    }

    try {
      await Supabase.initialize(
        url: BackendConfig.supabaseUrl,
        publishableKey: BackendConfig.supabaseAnonKey,
        authOptions: FlutterAuthClientOptions(
          autoRefreshToken: true,
          // The refresh token unlocks all server-side health data; keep it
          // in the keystore, not plaintext SharedPreferences.
          localStorage: SecureSessionStorage(),
        ),
      );

      _client = Supabase.instance.client;
      _ensureAuthStateListener();
      await _restoreAccountSession(keepSession: keepSession);
      _enabled = _cloudUserId != null;

      _logger.info('Cloud backend initialized with Supabase.');
    } catch (e, stackTrace) {
      _enabled = false;
      _lastInitializationError = e.toString();
      _logger.error('Failed to initialize cloud backend', e, stackTrace);
    }
  }

  /// Uses the stored session of an account, if there is one.
  ///
  /// The Privacy Policy says that a guest has no account on the server, so
  /// this never creates one. Feature flags are readable without a session.
  Future<void> _restoreAccountSession({bool keepSession = true}) async {
    _cloudUserId = null;
    _lastInitializationError = null;
    final session = _client?.auth.currentSession;
    if (session == null) return;
    if (!keepSession || session.user.isAnonymous) {
      await endSessionOnDevice();
      return;
    }
    _cloudUserId = session.user.id;
  }

  /// Forgets the session on this device. The account and its records on the
  /// server do not change.
  Future<void> endSessionOnDevice() async {
    if (_accountLink.value is VerifiedLink) _accountLink.value = null;
    _cloudUserId = null;
    _enabled = false;
    try {
      await _client?.auth
          .signOut(scope: SignOutScope.local)
          .timeout(const Duration(seconds: 5));
    } catch (e, stackTrace) {
      // The client removes the stored session before it contacts the server,
      // so a failed request leaves nothing on the device.
      _logger.warning('The server did not end the session', e, stackTrace);
    }
  }

  CloudAuthProfile _profileFromUser(User user) {
    final metadata = user.userMetadata ?? <String, dynamic>{};
    final fullName =
        (metadata['full_name'] ?? metadata['name'] ?? metadata['display_name'])
            ?.toString()
            .trim();
    final avatarUrl = metadata['avatar_url']?.toString().trim();

    return CloudAuthProfile(
      userId: user.id,
      email: user.email?.trim(),
      fullName: (fullName != null && fullName.isNotEmpty) ? fullName : null,
      avatarUrl: (avatarUrl != null && avatarUrl.isNotEmpty) ? avatarUrl : null,
    );
  }

  bool _isGoogleUser(User user) {
    final provider = user.appMetadata['provider']?.toString().toLowerCase();
    if (provider == 'google') return true;

    final providers = user.appMetadata['providers'];
    if (providers is List) {
      return providers
          .map((value) => value.toString().toLowerCase())
          .contains('google');
    }

    return false;
  }

  Future<CloudAuthProfile?> signInWithGoogle() async {
    _lastAuthFailure = null;
    if (!isConfigured) {
      _lastAuthFailure = AuthFailure.notConfigured;
      _lastInitializationError =
          'Cloud backend is not configured for Google sign-in.';
      return null;
    }

    if (_client == null) {
      await initialize();
    }

    if (_client == null) {
      _lastAuthFailure = AuthFailure.noConnection;
      return null;
    }

    _accountRequests += 1;
    try {
      final existingUser = _client!.auth.currentUser;
      if (existingUser != null && _isGoogleUser(existingUser)) {
        final profile = _profileFromUser(existingUser);
        _cloudUserId = profile.userId;
        _enabled = true;
        _lastInitializationError = null;
        return profile;
      }

      final initialUserId = existingUser?.id;
      final authStream = _client!.auth.onAuthStateChange;
      late final StreamSubscription<AuthState> subscription;
      final completer = Completer<CloudAuthProfile?>();
      var replayed = false;

      subscription = authStream.listen(
        (event) {
          final user = event.session?.user;
          if (user == null) return;
          if (user.id == initialUserId && !_isGoogleUser(user)) return;
          if (!_isGoogleUser(user)) return;

          if (!completer.isCompleted) {
            completer.complete(_profileFromUser(user));
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          // The return link carries an error when Google or the person refuses.
          if (!replayed || completer.isCompleted) return;
          completer.completeError(error, stackTrace);
        },
      );
      // The stream repeats its last event to a new listener, and that can be
      // the error of an earlier attempt. It arrives before this timer fires.
      await Future<void>.delayed(Duration.zero);
      replayed = true;
      _lastInitializationError = null;
      _pendingGoogleSignIn = completer;

      final CloudAuthProfile? profile;
      try {
        final launched = await _client!.auth.signInWithOAuth(
          OAuthProvider.google,
          redirectTo: BackendConfig.supabaseAuthRedirectUrl,
          // Android opens a full browser for Google in every mode.
          authScreenLaunchMode: kIsWeb
              ? LaunchMode.platformDefault
              : LaunchMode.inAppBrowserView,
        );

        if (!launched) {
          _lastAuthFailure = AuthFailure.unknown;
          return null;
        }

        profile = await completer.future.timeout(
          // Generous: typing a password in an external browser with
          // bradykinesia routinely exceeds short timeouts.
          const Duration(seconds: 180),
          onTimeout: () {
            final user = _client!.auth.currentUser;
            if (user != null && _isGoogleUser(user)) {
              return _profileFromUser(user);
            }
            // The page closes by itself now, so the person needs to know why.
            _lastAuthFailure = AuthFailure.timedOut;
            return null;
          },
        );
      } finally {
        _pendingGoogleSignIn = null;
        await subscription.cancel();
        await _closeSignInWindow();
      }

      if (profile != null) {
        _cloudUserId = profile.userId;
        _enabled = true;
        _lastInitializationError = null;
      }

      return profile;
    } catch (e, stackTrace) {
      _noteAuthFailure(e);
      _lastInitializationError = e.toString();
      _logger.error('Google sign-in failed', e, stackTrace);
      return null;
    } finally {
      _accountRequests -= 1;
    }
  }

  /// Stop waiting for a Google sign-in that the person has given up on.
  /// The waiting call returns null and leaves no error.
  void cancelGoogleSignIn() {
    final pending = _pendingGoogleSignIn;
    if (pending != null && !pending.isCompleted) pending.complete(null);
  }

  /// Close the in-app browser that shows the Google page. iOS keeps it on
  /// screen after the return link has reached the app.
  Future<void> _closeSignInWindow() async {
    if (kIsWeb) return;
    try {
      if (await supportsCloseForLaunchMode(LaunchMode.inAppBrowserView)) {
        await closeInAppWebView();
      }
    } catch (e, stackTrace) {
      // The sign-in result stands even if the window has to be closed by hand.
      _logger.error('Could not close the sign-in window', e, stackTrace);
    }
  }

  /// Cryptographically random nonce for the Apple ID token exchange; the
  /// SHA-256 digest goes to Apple and the raw value to Supabase so the token
  /// can only be redeemed by this sign-in attempt.
  String _generateRawNonce([int length = 32]) {
    const charset =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._';
    final random = Random.secure();
    return List.generate(
      length,
      (_) => charset[random.nextInt(charset.length)],
    ).join();
  }

  Future<CloudAuthProfile?> signInWithApple() async {
    _lastAuthFailure = null;
    if (!isConfigured) {
      _lastAuthFailure = AuthFailure.notConfigured;
      _lastInitializationError =
          'Cloud backend is not configured for Apple sign-in.';
      return null;
    }

    if (_client == null) {
      await initialize();
    }

    if (_client == null) {
      _lastAuthFailure = AuthFailure.noConnection;
      return null;
    }

    _accountRequests += 1;
    try {
      final rawNonce = _generateRawNonce();
      final hashedNonce = sha256.convert(utf8.encode(rawNonce)).toString();

      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: hashedNonce,
      );

      final idToken = credential.identityToken;
      if (idToken == null) {
        throw const AuthException('Apple did not return an identity token.');
      }

      final response = await _client!.auth.signInWithIdToken(
        provider: OAuthProvider.apple,
        idToken: idToken,
        nonce: rawNonce,
      );

      final user = response.user;
      if (user == null) {
        _lastAuthFailure = AuthFailure.unknown;
        return null;
      }

      var profile = _profileFromUser(user);

      // Apple shares the user's name only on the very first authorization,
      // and it never appears in the token metadata — capture it now.
      final appleName = [
        credential.givenName?.trim() ?? '',
        credential.familyName?.trim() ?? '',
      ].where((part) => part.isNotEmpty).join(' ');
      if ((profile.fullName == null || profile.fullName!.isEmpty) &&
          appleName.isNotEmpty) {
        profile = CloudAuthProfile(
          userId: profile.userId,
          email: profile.email,
          fullName: appleName,
          avatarUrl: profile.avatarUrl,
        );
      }

      _cloudUserId = profile.userId;
      _enabled = true;
      _lastInitializationError = null;
      return profile;
    } on SignInWithAppleAuthorizationException catch (e) {
      // The user closing the sheet is not an error.
      if (e.code == AuthorizationErrorCode.canceled) return null;
      _lastAuthFailure = AuthFailure.unknown;
      _lastInitializationError = e.toString();
      _logger.error('Apple sign-in failed', e, StackTrace.current);
      return null;
    } catch (e, stackTrace) {
      _noteAuthFailure(e);
      _lastInitializationError = e.toString();
      _logger.error('Apple sign-in failed', e, stackTrace);
      return null;
    } finally {
      _accountRequests -= 1;
    }
  }

  Future<CloudAuthProfile?> signUpWithEmailPassword({
    required String email,
    required String password,
  }) async {
    _lastAuthFailure = null;
    if (!isConfigured) {
      _lastAuthFailure = AuthFailure.notConfigured;
      _lastInitializationError =
          'Cloud backend is not configured for email sign-up.';
      return null;
    }
    if (_client == null) {
      await initialize();
    }
    if (_client == null) {
      _lastAuthFailure = AuthFailure.noConnection;
      return null;
    }

    _accountRequests += 1;
    try {
      final response = await _client!.auth.signUp(
        email: email.trim(),
        password: password,
        emailRedirectTo: BackendConfig.supabaseAuthRedirectUrl,
      );
      // Only trust the session returned by the sign-up itself. currentSession
      // can belong to another account, and its writes would then fail RLS.
      final session = response.session;
      if (session == null) {
        _cloudUserId = null;
        _enabled = false;
        _lastAuthFailure = AuthFailure.emailNotVerified;
        _lastInitializationError =
            'Check your email for a verification link, then sign in to finish setting up your account.';
        return null;
      }

      final user = response.user ?? session.user;
      final profile = _profileFromUser(user);
      _cloudUserId = profile.userId;
      _enabled = true;
      _lastInitializationError = null;
      return profile;
    } catch (e, stackTrace) {
      _noteAuthFailure(e);
      _lastInitializationError = e.toString();
      _logger.error('Email sign-up failed', e, stackTrace);
      return null;
    } finally {
      _accountRequests -= 1;
    }
  }

  Future<CloudAuthProfile?> signInWithEmailPassword({
    required String email,
    required String password,
  }) async {
    _lastAuthFailure = null;
    if (!isConfigured) {
      _lastAuthFailure = AuthFailure.notConfigured;
      _lastInitializationError =
          'Cloud backend is not configured for email sign-in.';
      return null;
    }
    if (_client == null) {
      await initialize();
    }
    if (_client == null) {
      _lastAuthFailure = AuthFailure.noConnection;
      return null;
    }

    _accountRequests += 1;
    try {
      final response = await _client!.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      final session = response.session;
      final user = response.user ?? session?.user;
      if (session == null || user == null) {
        _cloudUserId = null;
        _enabled = false;
        _lastAuthFailure = AuthFailure.unknown;
        _lastInitializationError =
            'Sign in completed, but no authenticated session was available.';
        return null;
      }
      final profile = _profileFromUser(user);
      _cloudUserId = profile.userId;
      _enabled = true;
      _lastInitializationError = null;
      return profile;
    } catch (e, stackTrace) {
      _noteAuthFailure(e);
      _lastInitializationError = e.toString();
      _logger.error('Email sign-in failed', e, stackTrace);
      return null;
    } finally {
      _accountRequests -= 1;
    }
  }

  Future<bool?> isCurrentUserEmailVerified() async {
    if (!isConfigured) return null;
    if (_client == null) {
      await initialize();
    }
    final user = _client?.auth.currentUser;
    if (user == null) return null;
    return user.emailConfirmedAt != null;
  }

  /// The consent record kept with the sign-in identity. It is empty for an
  /// account that has none, and null when the server did not answer.
  Future<Map<Object?, Object?>?> readConsentRecord() async {
    if (!hasFullAccount) return null;
    try {
      // The stored session can hold an older copy than the server.
      final answer = await _client!.auth.getUser();
      final record = answer.user?.userMetadata?['consent'];
      return record is Map ? record : const {};
    } catch (e, stackTrace) {
      _logger.warning('Consent record was not read', e, stackTrace);
      return null;
    }
  }

  /// Stores [record] with the sign-in identity, which account deletion
  /// removes.
  Future<void> saveConsentRecord(Map<String, String> record) async {
    if (!hasFullAccount) return;
    try {
      await _client!.auth.updateUser(UserAttributes(data: {'consent': record}));
    } catch (e, stackTrace) {
      _logger.warning('Consent record was not saved', e, stackTrace);
    }
  }

  Future<bool> resendEmailVerification(String email) async {
    _lastAuthFailure = null;
    if (!isConfigured) {
      _lastAuthFailure = AuthFailure.notConfigured;
      return false;
    }
    if (_client == null) {
      await initialize();
    }
    if (_client == null) {
      _lastAuthFailure = AuthFailure.noConnection;
      return false;
    }

    try {
      await _client!.auth.resend(
        type: OtpType.signup,
        email: email.trim(),
        emailRedirectTo: BackendConfig.supabaseAuthRedirectUrl,
      );
      return true;
    } catch (e, stackTrace) {
      _noteAuthFailure(e);
      _logger.error('Resend verification failed', e, stackTrace);
      return false;
    }
  }

  Future<bool> requestPasswordReset(String email) async {
    _lastAuthFailure = null;
    if (!isConfigured) {
      _lastAuthFailure = AuthFailure.notConfigured;
      _lastInitializationError =
          'Cloud backend is not configured for password recovery.';
      return false;
    }
    if (_client == null) {
      await initialize();
    }
    if (_client == null) {
      _lastAuthFailure = AuthFailure.noConnection;
      return false;
    }

    try {
      await _client!.auth.resetPasswordForEmail(
        email.trim(),
        redirectTo: BackendConfig.supabaseAuthRedirectUrl,
      );
      _lastInitializationError = null;
      return true;
    } catch (e, stackTrace) {
      _noteAuthFailure(e);
      _lastInitializationError = e.toString();
      _logger.error('Password reset request failed', e, stackTrace);
      return false;
    }
  }

  Future<bool> updatePassword(String password) async {
    _lastAuthFailure = null;
    final id = _client?.auth.currentUser?.id;
    if (id == null || id != (_recoveryUserId ?? _cloudUserId)) {
      _lastAuthFailure = AuthFailure.expiredLink;
      _lastInitializationError =
          'The password recovery link has expired. Request a new link.';
      return false;
    }

    try {
      final response = await _client!.auth.updateUser(
        UserAttributes(password: password),
      );
      if (response.user == null) {
        _lastInitializationError = 'The password could not be updated.';
        _lastAuthFailure = AuthFailure.unknown;
        return false;
      }
      _lastInitializationError = null;
      return true;
    } catch (e, stackTrace) {
      _noteAuthFailure(e);
      _lastInitializationError = e.toString();
      _logger.error('Password update failed', e, stackTrace);
      return false;
    }
  }

  Future<bool> signOut() async {
    if (_client == null) return false;

    try {
      await _client!.auth.signOut();
      _cloudUserId = null;
      _enabled = false;
      await _restoreAccountSession();
      _enabled = _cloudUserId != null;
      _lastInitializationError = null;
      return true;
    } catch (e, stackTrace) {
      _logger.error('Cloud sign out failed', e, stackTrace);
      return false;
    }
  }

  /// The authenticated cloud identity is the only acceptable row owner;
  /// callers cannot supply one, so a bug can never attempt writes as
  /// another user (RLS would reject them, but the client should not try).
  String? get _effectiveUser => _cloudUserId;

  Session? _sessionForFullAccount(String? userId) {
    final session = _client?.auth.currentSession;
    if (userId == null ||
        _effectiveUser != userId ||
        session == null ||
        session.user.id != userId ||
        session.user.isAnonymous) {
      return null;
    }
    return session;
  }

  /// The header that binds a request to the account [userId], also when the
  /// session changes before it is sent. Throws without a session of it.
  Future<String> _authorizationFor(String userId) async {
    var session = _sessionForFullAccount(userId);
    // The client only renews an expired token for requests without a header.
    if (session != null && session.isExpired) {
      await _client!.auth.refreshSession();
      session = _sessionForFullAccount(userId);
    }
    if (session == null) throw StateError('No session of this account');
    return 'Bearer ${session.accessToken}';
  }

  Future<bool> upsertUser({
    required String id,
    required String name,
    required int age,
    String? profileImage,
    String? email,
    bool overwrite = false,
  }) async {
    try {
      final authorization = await _authorizationFor(id);
      await _client!
          .from('users')
          .upsert(
            <String, dynamic>{
              'id': id,
              'name': name,
              'email': email,
              'age': age,
              'profile_image': profileImage,
              'updated_at': DateTime.now().toIso8601String(),
            },
            onConflict: 'id',
            // Existence-only by default: social actions must be able to
            // guarantee the FK target without overwriting a real profile with
            // whatever happens to be in memory (defaults on a fresh device).
            ignoreDuplicates: !overwrite,
          )
          .setHeader('Authorization', authorization);
      return true;
    } catch (e, stackTrace) {
      _logger.error('Cloud upsert user failed', e, stackTrace);
      return false;
    }
  }

  /// Changes the profile row of the account [id], and returns false when it
  /// has none. It never creates the row, because an account that was deleted
  /// would then look like an empty one. Throws without an answer.
  Future<bool> updateUser({
    required String id,
    required String name,
    required int age,
    required String profileImage,
    required String? email,
  }) async {
    final changed = await _client!
        .from('users')
        .update(<String, dynamic>{
          'name': name,
          'email': email,
          'age': age,
          'profile_image': profileImage,
          'updated_at': DateTime.now().toIso8601String(),
        })
        .eq('id', id)
        .select('id')
        .setHeader('Authorization', await _authorizationFor(id));
    return changed.isNotEmpty;
  }

  /// Deletes the profile row of the account [id], and with it everything that
  /// the account stores. Every table with rows of a person refers to it with
  /// "on delete cascade", so the server removes all of them or none. Deleting
  /// the tables one by one would let another device load an account that is
  /// already empty and still exists.
  ///
  /// Two tables stay until the sign-in record is removed, and the app may not
  /// change them: the time of the last deleted Motion Coach history, and the
  /// times of community posts for the posting limit.
  Future<bool> deleteUser(String id) async {
    // A degraded session (anonymous bootstrap after a failed token
    // refresh) makes every RLS-guarded delete a silent no-op; reporting
    // success then tells the patient their data was destroyed while all
    // of it survives server-side.
    final userId = id;
    if (_sessionForFullAccount(userId) == null) {
      _logger.error('Refusing account data deletion without a full session');
      return false;
    }

    try {
      // A result without a row means that row level security hid it.
      final deletedRows = await _client!
          .from('users')
          .delete()
          .eq('id', userId)
          .select('id')
          .setHeader('Authorization', await _authorizationFor(userId));
      if (deletedRows.isEmpty) {
        _logger.error(
          'Account deletion removed no profile row; session identity '
          'likely degraded',
        );
        return false;
      }
      return true;
    } catch (e, stackTrace) {
      _logger.error('Cloud delete user failed', e, stackTrace);
      return false;
    }
  }

  /// The profile row of the account [id], or null when it has none. Throws
  /// without a session of that account, because the server then shows no rows.
  Future<Map<String, dynamic>?> getUser(String id) async {
    try {
      final result = await _withRetry<Map<String, dynamic>?>(
        'get user',
        () async => _client!
            .from('users')
            .select()
            .eq('id', id)
            .setHeader('Authorization', await _authorizationFor(id))
            .maybeSingle(),
      );
      return result;
    } catch (e, stackTrace) {
      // Rethrow like the health getters: a transient failure must stay
      // distinguishable from "profile row absent", because callers treat
      // null as confirmed absence and may discard the stored user ID.
      _logger.error('Cloud get user failed', e, stackTrace);
      rethrow;
    }
  }

  /// Rows asked for in one page. The server can return fewer, because a
  /// project has its own limit for one response.
  static const int _pageSize = 1000;

  /// Reads every row that [userId] owns in [table], in no useful order.
  ///
  /// The pages follow the key column, so rows that are added or removed
  /// between two pages cannot shift the others. Only an empty page ends the
  /// reading: a short one can come from the server's own limit. The result is
  /// complete or the call throws, because callers replace what the device has
  /// with it.
  Future<List<Map<String, dynamic>>> _readAll(
    String table, {
    required String userId,
    String columns = '*',
    String owner = 'user_id',
    String key = 'id',
  }) async {
    final rows = <Map<String, dynamic>>[];
    final seen = <String>{};
    String? last;
    while (true) {
      final after = last;
      final page = await _withRetry<List<dynamic>>('read $table', () async {
        final query = _client!
            .from(table)
            .select(columns)
            .eq(owner, userId)
            .setHeader('Authorization', await _authorizationFor(userId));
        return (after == null ? query : query.gt(key, after))
            .order(key, ascending: true)
            .limit(_pageSize);
      });
      // Without a session of this account, row level security answers with an
      // empty page, which would look like the end of the history.
      if (_effectiveUser != userId || _client?.auth.currentUser?.id != userId) {
        throw StateError('The account changed while $table was read');
      }
      if (page.isEmpty) return rows;
      for (final row in List<Map<String, dynamic>>.from(page)) {
        last = row[key] as String;
        // A server that ignores the filter would repeat rows without an end.
        // The order is not compared here, because the database can sort text
        // differently than Dart does.
        if (!seen.add(last)) {
          throw StateError('The server repeated a row of $table');
        }
        rows.add(row);
      }
    }
  }

  Future<List<Map<String, dynamic>>> getLogs(String userId) =>
      _readAll('logs', userId: userId);

  Future<List<Map<String, dynamic>>> getSchedules(String userId) =>
      _readAll('schedules', userId: userId);

  /// Remote feature flags, readable by any session including anonymous
  /// bootstrap ones. Returns null on any failure so callers keep their
  /// cached values; a flag fetch must never be able to disable a feature
  /// just because the network was down.
  Future<Map<String, bool>?> fetchAppFlags() async {
    final client = _client;
    if (client == null) return null;
    try {
      final result = await client
          .from('app_flags')
          .select('key, enabled')
          .timeout(const Duration(seconds: 4));
      return <String, bool>{
        for (final row in List<Map<String, dynamic>>.from(result))
          if (row['key'] is String)
            row['key'] as String: row['enabled'] == true,
      };
    } catch (e, stackTrace) {
      _logger.warning('App flags fetch failed', e, stackTrace);
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> getRecoverySessions(String userId) =>
      _readAll('recovery_sessions', userId: userId);

  /// Sweeps the account's motion history through the requested deletion time.
  Future<bool> deleteAllMotionSessionsRemote({DateTime? through}) async {
    final userId = _effectiveUser;
    if (!isEnabled || !hasFullAccount || userId == null) return false;
    try {
      return await _withRetry<bool>('delete all motion sessions', () async {
        await _client!
            .rpc(
              'delete_my_motion_sessions',
              params: through == null
                  ? null
                  : <String, dynamic>{
                      'p_through': through.toUtc().toIso8601String(),
                    },
            )
            .setHeader('Authorization', await _authorizationFor(userId));
        return _sessionForFullAccount(userId) != null;
      });
    } catch (e, stackTrace) {
      _logger.warning('Bulk motion session deletion failed', e, stackTrace);
      return false;
    }
  }

  /// Reconciles another device's account-wide sweep and per-session deletions.
  Future<({DateTime? cutoff, Set<String> deletedIds})>
  getMotionSessionDeletions(List<String> localIds) async {
    const empty = (cutoff: null, deletedIds: <String>{});
    final userId = _effectiveUser;
    if (!hasFullAccount || userId == null) return empty;
    // The server function reads this many ids of one request.
    const chunkSize = 60;
    DateTime? cutoff;
    final deletedIds = <String>{};
    try {
      // The cutoff is needed without local sessions as well, so there is
      // always one request.
      for (
        var start = 0;
        start == 0 || start < localIds.length;
        start += chunkSize
      ) {
        final result = await _withRetry<Map<String, dynamic>>(
          'fetch motion session deletions',
          () async {
            return _client!
                .rpc<Map<String, dynamic>>(
                  'get_my_motion_session_deletions',
                  params: <String, dynamic>{
                    'p_local_ids': localIds
                        .skip(start)
                        .take(chunkSize)
                        .toList(),
                  },
                )
                .setHeader('Authorization', await _authorizationFor(userId));
          },
        );
        // The cutoff only moves forward, so the last answer has the latest.
        if (result['cutoff'] case final String time) {
          cutoff = DateTime.parse(time);
        }
        deletedIds.addAll((result['deleted_ids'] as List).cast<String>());
      }
      return (cutoff: cutoff, deletedIds: deletedIds);
    } on PostgrestException catch (error) {
      if (error.code == '42883' || error.code == 'PGRST202') return empty;
      rethrow;
    }
  }

  /// Fetches or generates the optional AI summary of one synced session.
  Future<MotionSummaryReply> getMotionSessionSummary(String sessionId) async {
    if (!isEnabled || !hasFullAccount) return (text: null, isFinal: true);
    try {
      final response = await _client!.functions.invoke(
        'motion_summary',
        headers: {'Authorization': await _authorizationFor(_cloudUserId!)},
        body: <String, dynamic>{'session_id': sessionId},
      );
      return (text: checkedMotionSummary(response.data), isFinal: true);
    } on FunctionException catch (error) {
      _logger.info('Motion summary unavailable (status ${error.status})');
      // The session is not on the server until the next sync has finished.
      return (text: null, isFinal: error.status != 404);
    } catch (_) {
      _logger.info('Motion summary unavailable');
      return (text: null, isFinal: false);
    }
  }

  /// The raw evaluation document is left out: history screens show the parsed
  /// record, and the evidence of every session would multiply the size of a
  /// load.
  Future<List<Map<String, dynamic>>> getMotionSessions(String userId) =>
      _readAll(
        'motion_sessions',
        userId: userId,
        columns:
            'id, routine_id, routine_name, engine_version, completed_at, '
            'overall_score, record, client_updated_at, last_mutation_id',
      );

  Future<List<Map<String, dynamic>>> getMedicationEvents(String userId) =>
      _readAll('medication_events', userId: userId);

  Future<Set<String>> applyHealthMutations(
    List<Map<String, dynamic>> mutations, {
    String? expectedUserId,
  }) async {
    if (!isEnabled || mutations.isEmpty) return <String>{};
    final userId = expectedUserId ?? _effectiveUser!;

    try {
      final result = await _withRetry<dynamic>(
        'apply health mutation batch',
        () async {
          return _client!
              .rpc(
                'apply_health_mutations',
                params: <String, dynamic>{'p_mutations': mutations},
              )
              .setHeader('Authorization', await _authorizationFor(userId));
        },
      );
      if (result is List) {
        return result
            .map((value) => value.toString())
            .where((value) => value.isNotEmpty)
            .toSet();
      }
      return <String>{};
    } catch (e, stackTrace) {
      // Rethrow so the replay loop stops: an empty ack means "the server
      // rejected this batch" (continue to the next batch), while a
      // transport failure means every later batch would fail too.
      _logger.error('Cloud mutation batch failed', e, stackTrace);
      rethrow;
    }
  }

  /// One page of posts. The filters apply on the server, so they cover every
  /// post and not only those on the device.
  ///
  /// [before] is the time of the last post of the page above. The next page
  /// starts there and goes on to older posts, or to newer ones with
  /// [oldestFirst].
  Future<List<Map<String, dynamic>>> getCommunityPosts({
    int limit = 100,
    DateTime? before,
    String search = '',
    String? topic,
    String? authorId,
    bool oldestFirst = false,
  }) async {
    if (!isEnabled) return <Map<String, dynamic>>[];

    try {
      final result = await _withRetry<List<dynamic>>(
        'get community posts',
        () async {
          var query = _client!.from('community_posts').select();
          if (before?.toUtc().toIso8601String() case final time?) {
            query = oldestFirst
                ? query.gt('created_at', time)
                : query.lt('created_at', time);
          }
          if (authorId != null) query = query.eq('user_id', authorId);
          // A post without a topic counts as a general one.
          if (topic != null) {
            query = topic == 'General'
                ? query.or('category.eq.General,category.is.null')
                : query.eq('category', topic);
          }
          if (search.trim().isNotEmpty) {
            final pattern = searchPattern(search);
            query = query.or(
              'content.ilike.$pattern,user_name.ilike.$pattern,'
              'category.ilike.$pattern',
            );
          }
          return query.order('created_at', ascending: oldestFirst).limit(limit);
        },
      );
      return List<Map<String, dynamic>>.from(result);
    } catch (e, stackTrace) {
      // Rethrow like the health getters: returning [] here made the
      // caller clear and PERSIST an empty feed over the cached one, so a
      // tunnel ride silently destroyed the offline community cache.
      _logger.error('Cloud get posts failed', e, stackTrace);
      rethrow;
    }
  }

  /// [text] as a quoted PostgREST value that matches it anywhere.
  ///
  /// The characters that LIKE reads as wildcards are escaped, and then the
  /// ones that would end the quoted value. PostgREST turns `*` into a
  /// wildcard with no way to escape it, so it matches any one character.
  @visibleForTesting
  static String searchPattern(String text) {
    final literal = text
        .trim()
        .replaceAllMapped(RegExp(r'[\\%_]'), (match) => '\\${match[0]}')
        .replaceAll('*', '_');
    final quoted = literal.replaceAllMapped(
      RegExp(r'[\\"]'),
      (match) => '\\${match[0]}',
    );
    return '"%$quoted%"';
  }

  /// Server-side count of the caller's own posts, so the profile stat is
  /// exact instead of derived from whatever feed window happens to be
  /// loaded. Returns null on failure.
  Future<int?> getOwnPostCount(String userId) async {
    if (!isEnabled) return null;
    try {
      final count = await _withRetry<int>('count own posts', () async {
        return _client!
            .from('community_posts')
            .count(CountOption.exact)
            .eq('user_id', userId);
      });
      return count;
    } catch (e, stackTrace) {
      _logger.error('Cloud own post count failed', e, stackTrace);
      return null;
    }
  }

  Future<Set<String>> getLikedPostIds({
    required String userId,
    required List<String> postIds,
  }) async {
    if (!isEnabled || postIds.isEmpty) return <String>{};

    try {
      final effectiveUserId = _effectiveUser;
      if (effectiveUserId == null) return <String>{};

      final result = await _withRetry<List<dynamic>>(
        'get liked post ids',
        () async {
          return _client!
              .from('community_post_likes')
              .select('post_id')
              .eq('user_id', effectiveUserId)
              .inFilter('post_id', postIds);
        },
      );

      return result
          .map((row) => row['post_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet();
    } catch (e, stackTrace) {
      _logger.error('Cloud get liked posts failed', e, stackTrace);
      return <String>{};
    }
  }

  /// Maps a server-side community write failure to a user-honest message,
  /// or null when the cause is unrecognized. Server triggers reject with
  /// specific exception text (rate limit, length) that the generic
  /// "unable right now" copy used to hide.
  static String? communityRejectionMessage(Object error) {
    if (error is! PostgrestException) return null;
    final message = error.message.toLowerCase();
    if (message.contains('rate limit')) {
      return "You've reached the hourly limit for sharing. "
          'Try again later.';
    }
    if (message.contains('length out of bounds')) {
      return 'This is too long to share. Shorten it and try again.';
    }
    return null;
  }

  /// Returns the public name on the saved text, or null when it was not saved.
  Future<String?> saveCommunityPost({
    required String id,
    required String userId,
    required String userName,
    required String content,
    String? category,
    String? profileImage,
  }) async {
    if (!isEnabled) return null;

    try {
      final effectiveUserId = _effectiveUser;
      if (effectiveUserId == null) return null;

      return await _withRetry<String>(
        'save community post',
        () => _publish('community_posts', <String, dynamic>{
          'id': id,
          'user_id': effectiveUserId,
          'user_name': userName,
          'profile_image': profileImage,
          'content': content,
          'category': category,
          'updated_at': DateTime.now().toIso8601String(),
        }),
      );
    } catch (e, stackTrace) {
      _logger.error('Cloud save post failed', e, stackTrace);
      if (communityRejectionMessage(e) != null) rethrow;
      return null;
    }
  }

  /// Saves a post or a comment once, however often it is sent, and returns
  /// the public name that the server gave it.
  Future<String> _publish(String table, Map<String, dynamic> row) async {
    var saved = await _client!
        .from(table)
        .upsert(row, onConflict: 'id', ignoreDuplicates: true)
        .select('user_name');
    if (saved.isEmpty) {
      // An earlier attempt saved it, and its answer was lost.
      saved = await _client!
          .from(table)
          .select('user_name')
          .eq('id', row['id'] as String);
    }
    return (saved.firstOrNull ?? row)['user_name'] as String;
  }

  Future<bool> updateCommunityPost({
    required String postId,
    required String content,
    String? category,
  }) async {
    if (!isEnabled) return false;

    try {
      final result = await _withRetry<Map<String, dynamic>?>(
        'update community post',
        () async {
          return _client!
              .from('community_posts')
              .update(<String, dynamic>{
                'content': content,
                'category': category,
                'updated_at': DateTime.now().toIso8601String(),
              })
              .eq('id', postId)
              .select('id')
              .maybeSingle();
        },
      );

      return result != null;
    } catch (e, stackTrace) {
      _logger.error('Cloud update post failed', e, stackTrace);
      return false;
    }
  }

  Future<bool> deleteCommunityPost(String postId) async {
    if (!isEnabled) return false;

    try {
      final deleted = await _withRetry<Map<String, dynamic>?>(
        'delete community post',
        () async {
          return _client!
              .from('community_posts')
              .delete()
              .eq('id', postId)
              .select('id')
              .maybeSingle();
        },
      );
      return deleted != null;
    } catch (e, stackTrace) {
      _logger.error('Cloud delete post failed', e, stackTrace);
      return false;
    }
  }

  Future<bool> deleteCommunityComment(String commentId) async {
    if (!isEnabled) return false;

    try {
      final deleted = await _withRetry<Map<String, dynamic>?>(
        'delete community comment',
        () async {
          return _client!
              .from('community_comments')
              .delete()
              .eq('id', commentId)
              .select('id')
              .maybeSingle();
        },
      );
      return deleted != null;
    } catch (e, stackTrace) {
      _logger.error('Cloud delete comment failed', e, stackTrace);
      return false;
    }
  }

  Future<bool> incrementPostLike(String postId) async {
    if (!isEnabled) return false;

    try {
      await _withRetry<void>('increment post like via rpc', () async {
        await _client!.rpc(
          'increment_post_like',
          params: {'p_post_id': postId},
        );
      });
      return true;
    } catch (e, stackTrace) {
      _logger.error('Cloud like RPC failed', e, stackTrace);
      return false;
    }
  }

  Future<bool?> likeCommunityPost({
    required String postId,
    required String userId,
  }) async {
    if (!isEnabled) return null;

    try {
      final effectiveUserId = _effectiveUser;
      if (effectiveUserId == null) return null;

      await _withRetry<void>('insert community post like', () async {
        await _client!.from('community_post_likes').insert(<String, dynamic>{
          'post_id': postId,
          'user_id': effectiveUserId,
        });
      });
    } on PostgrestException catch (e, stackTrace) {
      if (e.code == '23505') {
        return false;
      }
      _logger.error('Cloud like insert failed', e, stackTrace);
      return null;
    } catch (e, stackTrace) {
      _logger.error('Cloud like insert failed', e, stackTrace);
      return null;
    }

    final incremented = await incrementPostLike(postId);
    if (!incremented) return null;
    return true;
  }

  Future<bool> setUserBlock({
    required String blockerId,
    required String blockedId,
    required bool blocked,
  }) async {
    if (!isEnabled) return false;
    try {
      if (blocked) {
        await _withRetry<void>('block community user', () async {
          await _client!
              .from('community_user_blocks')
              .upsert(
                <String, String>{
                  'blocker_id': blockerId,
                  'blocked_id': blockedId,
                },
                onConflict: 'blocker_id,blocked_id',
                ignoreDuplicates: true,
              );
        });
      } else {
        await _withRetry<void>('unblock community user', () async {
          await _client!
              .from('community_user_blocks')
              .delete()
              .eq('blocker_id', blockerId)
              .eq('blocked_id', blockedId);
        });
      }
      return true;
    } catch (e, stackTrace) {
      _logger.error('Cloud block update failed', e, stackTrace);
      return false;
    }
  }

  /// Returns null on failure so callers can tell "no blocks" apart from
  /// "could not fetch" and keep their local set instead of clearing it.
  Future<Set<String>?> getBlockedUserIds(String blockerId) async {
    if (!isEnabled) return null;
    try {
      final result = await _readAll(
        'community_user_blocks',
        userId: blockerId,
        columns: 'blocked_id',
        owner: 'blocker_id',
        key: 'blocked_id',
      );
      return result
          .map((row) => row['blocked_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet();
    } catch (e, stackTrace) {
      _logger.error('Cloud get blocks failed', e, stackTrace);
      return null;
    }
  }

  /// Records a unique per-user report; the RPC hides the post after three
  /// distinct reporters.
  Future<bool> reportCommunityPost({
    required String postId,
    String? reason,
  }) async {
    if (!isEnabled) return false;
    try {
      await _withRetry<void>('report community post', () async {
        await _client!.rpc(
          'report_post',
          params: {'p_post_id': postId, 'p_reason': reason ?? ''},
        );
      });
      return true;
    } catch (e, stackTrace) {
      _logger.error('Cloud report post failed', e, stackTrace);
      return false;
    }
  }

  /// Records a unique per-user report; the RPC hides the comment after
  /// three distinct reporters.
  Future<bool> reportCommunityComment({
    required String commentId,
    String? reason,
  }) async {
    if (!isEnabled) return false;
    try {
      await _withRetry<void>('report community comment', () async {
        await _client!.rpc(
          'report_comment',
          params: {'p_comment_id': commentId, 'p_reason': reason ?? ''},
        );
      });
      return true;
    } catch (e, stackTrace) {
      _logger.error('Cloud report comment failed', e, stackTrace);
      return false;
    }
  }

  /// Deletes the caller's auth identity and data via the delete_account
  /// edge function. The function deletes the account of the token it receives,
  /// so the token is always the one of [uid].
  Future<AccountDeletionResult> deleteAccountViaFunction(String uid) async {
    final String authorization;
    try {
      authorization = await _authorizationFor(uid);
    } catch (e, stackTrace) {
      _logger.error('No session for the account deletion', e, stackTrace);
      return AccountDeletionResult.failed;
    }
    try {
      final response = await _client!.functions.invoke(
        'delete_account',
        headers: {'Authorization': authorization},
      );
      final data = response.data;
      if (data is Map && data['ok'] == true) {
        // partial: data rows destroyed but the auth identity survived;
        // the user must be told deletion mostly succeeded, not that it
        // failed outright.
        return data['partial'] == true
            ? AccountDeletionResult.partial
            : AccountDeletionResult.deleted;
      }
      return AccountDeletionResult.failed;
    } on FunctionException catch (e, stackTrace) {
      if (e.status == 404) return AccountDeletionResult.unavailable;
      _logger.error('Account deletion function failed', e, stackTrace);
      // The function names its error when it has deleted nothing. Any other
      // answer, such as a timeout, comes from the service in front of it.
      return e.details is Map && (e.details as Map).containsKey('error')
          ? AccountDeletionResult.failed
          : AccountDeletionResult.unknown;
    } catch (e, stackTrace) {
      _logger.error('Account deletion function failed', e, stackTrace);
      return AccountDeletionResult.unknown;
    }
  }

  /// Removes the caller's like. Returns true when a like was removed,
  /// false when no like existed, and null on failure.
  Future<bool?> unlikeCommunityPost({
    required String postId,
    required String userId,
  }) async {
    if (!isEnabled) return null;

    List<dynamic> deleted;
    try {
      final effectiveUserId = _effectiveUser;
      if (effectiveUserId == null) return null;

      deleted = await _withRetry<List<dynamic>>(
        'delete community post like',
        () async {
          return _client!
              .from('community_post_likes')
              .delete()
              .eq('post_id', postId)
              .eq('user_id', effectiveUserId)
              .select('post_id');
        },
      );
    } catch (e, stackTrace) {
      _logger.error('Cloud unlike failed', e, stackTrace);
      return null;
    }
    if (deleted.isEmpty) return false;

    try {
      await _withRetry<void>('refresh post like count via rpc', () async {
        await _client!.rpc(
          'refresh_post_like_count',
          params: {'p_post_id': postId},
        );
      });
    } catch (e, stackTrace) {
      // The like row is already gone; the counter refresh is best-effort
      // and idempotent, so a failure only leaves the count stale until the
      // next like/unlike touches it.
      _logger.warning('Like refresh RPC failed', e, stackTrace);
    }
    return true;
  }

  Future<List<Map<String, dynamic>>> getCommunityComments(String postId) async {
    if (!isEnabled) return <Map<String, dynamic>>[];

    try {
      final result = await _withRetry<List<dynamic>>(
        'get community comments',
        () async {
          return _client!
              .from('community_comments')
              .select()
              .eq('post_id', postId)
              // A very long thread keeps its newest comments, so a person
              // always sees the one they just wrote.
              .order('created_at', ascending: false)
              .limit(500);
        },
      );
      return List<Map<String, dynamic>>.from(result.reversed);
    } catch (e, stackTrace) {
      // Rethrown, because an empty list would say that nobody commented and
      // would replace the saved comments.
      _logger.error('Cloud get comments failed', e, stackTrace);
      rethrow;
    }
  }

  Future<Map<String, int>> getCommunityCommentCounts(
    List<String> postIds,
  ) async {
    if (!isEnabled || postIds.isEmpty) return <String, int>{};

    // Aggregate server-side: transferring every comment row just to count
    // them grows with total community activity.
    try {
      final result = await _withRetry<List<dynamic>>(
        'get community comment counts via rpc',
        () async {
          return await _client!.rpc(
                'get_comment_counts',
                params: {'p_post_ids': postIds},
              )
              as List<dynamic>;
        },
      );
      final counts = <String, int>{};
      for (final row in result) {
        final postId = row['post_id']?.toString() ?? '';
        if (postId.isEmpty) continue;
        counts[postId] = (row['comment_count'] as num?)?.toInt() ?? 0;
      }
      return counts;
    } catch (e, stackTrace) {
      _logger.warning(
        'Comment count RPC unavailable, falling back to row scan',
        e,
        stackTrace,
      );
    }

    // Compatibility fallback for schemas without the RPC.
    try {
      final result = await _withRetry<List<dynamic>>(
        'get community comment counts',
        () async {
          return _client!
              .from('community_comments')
              .select('post_id')
              .inFilter('post_id', postIds);
        },
      );

      final counts = <String, int>{};
      for (final row in result) {
        final postId = row['post_id']?.toString() ?? '';
        if (postId.isEmpty) continue;
        counts[postId] = (counts[postId] ?? 0) + 1;
      }
      return counts;
    } catch (e, stackTrace) {
      _logger.error('Cloud get comment counts failed', e, stackTrace);
      return <String, int>{};
    }
  }

  /// Returns the public name on the saved text, or null when it was not saved.
  Future<String?> saveCommunityComment({
    required String id,
    required String postId,
    required String userId,
    required String userName,
    required String content,
    String? profileImage,
  }) async {
    if (!isEnabled) return null;

    try {
      final effectiveUserId = _effectiveUser;
      if (effectiveUserId == null) return null;

      return await _withRetry<String>(
        'save community comment',
        () => _publish('community_comments', <String, dynamic>{
          'id': id,
          'post_id': postId,
          'user_id': effectiveUserId,
          'user_name': userName,
          'profile_image': profileImage,
          'content': content,
        }),
      );
    } catch (e, stackTrace) {
      _logger.error('Cloud save comment failed', e, stackTrace);
      if (communityRejectionMessage(e) != null) rethrow;
      return null;
    }
  }
}
