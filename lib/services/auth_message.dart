/// What to tell a person after an account request that did not succeed.
class AuthMessage {
  const AuthMessage(this.title, this.detail, {this.isCancellation = false});

  /// What happened, without a period.
  final String title;

  /// What to do next.
  final String detail;

  /// True when the person closed the sign-in themselves, which is not an
  /// error.
  final bool isCancellation;

  static const cancelled = AuthMessage(
    'Sign-in cancelled',
    'You can try again at any time.',
    isCancellation: true,
  );

  static const noConnection = AuthMessage(
    "Couldn't connect",
    'Check your internet connection and try again.',
  );

  static const notAvailable = AuthMessage(
    "Accounts aren't available right now",
    'Try again later. You can keep using ParkiWell without an account.',
  );

  /// Reads the text of [error], because the account service reports most
  /// failures as text.
  factory AuthMessage.from(Object error, {required bool isSignUp}) {
    final text = error.toString().toLowerCase();
    bool has(List<String> parts) => parts.any(text.contains);

    if (has(['cancelled', 'canceled', 'denied'])) return cancelled;
    if (has(['invalid login', 'invalid credentials', 'wrong password'])) {
      return const AuthMessage(
        'Incorrect email or password',
        'Check both and try again. If you forgot your password, you can reset '
            'it below.',
      );
    }
    if (has(['already registered', 'already exists'])) {
      return const AuthMessage(
        'This email already has an account',
        'Sign in instead, or use a different email address.',
      );
    }
    if (has([
      'verification link',
      'check your email',
      'email confirmation',
      'not confirmed',
    ])) {
      return const AuthMessage(
        'Verify your email address',
        'Open the link in the email we sent you, then sign in.',
      );
    }
    if (has(['rate limit', 'rate_limit', 'too many'])) {
      return const AuthMessage(
        'Too many attempts',
        'Wait a few minutes, then try again.',
      );
    }
    if (has(['weak_password', 'weak password', 'password should'])) {
      return const AuthMessage(
        'Choose a stronger password',
        'Use at least 8 characters, and avoid common passwords.',
      );
    }
    if (has(['network', 'connection', 'socket', 'host lookup', 'timeout'])) {
      return noConnection;
    }
    if (text.contains('cloud') && text.contains('config')) return notAvailable;
    return AuthMessage(
      isSignUp ? "Couldn't create your account" : "Couldn't sign you in",
      'Try again in a few minutes.',
    );
  }
}

/// Explains why a new password was not saved. [error] is the text of the
/// account service, or null when it gave none.
String passwordUpdateMessage(String? error) {
  final text = error?.toLowerCase() ?? '';
  if (text.contains('different from the old') ||
      text.contains('same_password')) {
    return 'This is your current password. Choose a different one.';
  }
  if (text.contains('weak') || text.contains('password should')) {
    return 'Choose a stronger password. Use at least 8 characters, and avoid '
        'common passwords.';
  }
  if (text.contains('expired')) {
    return 'This recovery link has expired. Request a new one from the '
        'sign-in screen.';
  }
  if (text.contains('network') ||
      text.contains('connection') ||
      text.contains('socket') ||
      text.contains('host lookup')) {
    return "Couldn't connect. Check your internet connection and try again.";
  }
  return "Couldn't change your password. Try again, or request a new recovery "
      'link from the sign-in screen.';
}
