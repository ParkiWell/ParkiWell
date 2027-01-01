import 'auth_failure.dart';

/// What to tell a person after an account request that did not succeed.
class AuthMessage {
  const AuthMessage(this.title, this.detail);

  /// What happened, without a period.
  final String title;

  /// What to do next.
  final String detail;

  static const noConnection = AuthMessage(
    "Couldn't connect",
    'Check your internet connection and try again.',
  );

  static const notAvailable = AuthMessage(
    "Accounts aren't available right now",
    'Try again later. You can keep using ParkiWell without an account.',
  );

  /// For an account that is signed in while its profile could not be saved.
  static const notFinished = AuthMessage(
    "Couldn't finish signing you in",
    "Your records on this device haven't changed. Try signing in again in a "
        'few minutes.',
  );

  static const otherAccount = AuthMessage(
    'This device has records from another account',
    'Sign in to that account. If you sign out instead, its records will be '
        "removed from this device, and any changes that weren't backed up "
        'will be lost.',
  );

  static const linkExpired = AuthMessage(
    'This link has expired',
    'It may be too old or already used. Request a new link, or sign in if '
        "you've already confirmed your address.",
  );

  static const emailRefused = AuthMessage(
    "This email address can't be used",
    'Check it, or use a different one.',
  );

  static const tooManyAttempts = AuthMessage(
    'Too many attempts',
    'Wait a few minutes, then try again.',
  );

  /// Explains a sign-in or a sign-up.
  factory AuthMessage.of(AuthFailure failure, {required bool isSignUp}) =>
      switch (failure) {
        AuthFailure.wrongCredentials => const AuthMessage(
          'The email address or password is incorrect',
          'Check both and try again. If you forgot your password, you can '
              'reset it below.',
        ),
        // It does not say that the address has an account. In an app about
        // Parkinson's that tells something about the health of its owner.
        AuthFailure.emailInUse => const AuthMessage(
          "Couldn't create your account",
          'If you already have an account, sign in or reset your password '
              'instead.',
        ),
        AuthFailure.emailRefused => emailRefused,
        AuthFailure.expiredLink => linkExpired,
        AuthFailure.otherAccount => otherAccount,
        AuthFailure.emailNotVerified => const AuthMessage(
          'Confirm your email address',
          'Open the link in the email we sent you, then sign in.',
        ),
        AuthFailure.rateLimited => tooManyAttempts,
        AuthFailure.weakPassword => const AuthMessage(
          'Choose a stronger password',
          'Use at least 8 characters, and avoid common passwords.',
        ),
        AuthFailure.noConnection => noConnection,
        AuthFailure.timedOut => const AuthMessage(
          'Sign-in took too long',
          "The sign-in page was closed. Try again when you're ready.",
        ),
        AuthFailure.notConfigured => notAvailable,
        AuthFailure.canceled ||
        AuthFailure.samePassword ||
        AuthFailure.unknown => AuthMessage(
          isSignUp ? "Couldn't create your account" : "Couldn't sign you in",
          'Try again in a few minutes.',
        ),
      };

  /// Explains why an email with a link was not sent.
  factory AuthMessage.emailNotSent(AuthFailure? failure) => switch (failure) {
    AuthFailure.rateLimited => tooManyAttempts,
    AuthFailure.emailRefused => emailRefused,
    AuthFailure.noConnection => noConnection,
    AuthFailure.notConfigured => notAvailable,
    _ => const AuthMessage(
      "Couldn't send the email",
      'Try again in a few minutes.',
    ),
  };
}

/// Explains why a new password was not saved.
String passwordNotSaved(AuthFailure? failure) => switch (failure) {
  AuthFailure.samePassword =>
    'This is your current password. Choose a different one.',
  AuthFailure.weakPassword =>
    'Choose a stronger password. Use at least 8 characters, and avoid '
        'common passwords.',
  AuthFailure.expiredLink =>
    'This reset link has expired. Request a new one from the sign-in '
        'screen.',
  AuthFailure.rateLimited =>
    'Too many attempts. Wait a few minutes, then try again.',
  AuthFailure.noConnection =>
    "Couldn't connect. Check your internet connection and try again.",
  _ =>
    "Couldn't change your password. Try again, or request a new reset link "
        'from the sign-in screen.',
};
