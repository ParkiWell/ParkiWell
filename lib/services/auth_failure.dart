import 'dart:async' show TimeoutException;
import 'dart:io' show HandshakeException, SocketException;

import 'package:supabase_flutter/supabase_flutter.dart';

/// Why an account request did not succeed.
///
/// The kind comes from the type and the code of the error, never from its
/// text. A text such as "access denied" also appears when the service refuses a
/// request, and that must not look like something the person canceled.
enum AuthFailure {
  /// The person refused on the page of the sign-in provider.
  canceled,
  wrongCredentials,
  emailInUse,

  /// The service does not accept this address.
  emailRefused,
  emailNotVerified,
  rateLimited,
  weakPassword,
  samePassword,

  /// The link from an email is too old, or was used before.
  expiredLink,
  noConnection,

  /// The page of the sign-in provider stayed open for too long.
  timedOut,

  /// The records on this device belong to a different account.
  otherAccount,

  /// This version of the app has no account service.
  notConfigured,
  unknown;

  factory AuthFailure.of(Object error) => switch (error) {
    AuthWeakPasswordException() => weakPassword,
    AuthSessionMissingException() => expiredLink,
    // With a status the server did answer, and the connection works.
    AuthRetryableFetchException(statusCode: null) => noConnection,
    SocketException() ||
    HandshakeException() ||
    TimeoutException() => noConnection,
    AuthException(:final code, :final statusCode) => _ofCode(code, statusCode),
    _ => unknown,
  };

  /// Whether [error] means that a link from an email cannot sign anyone in.
  ///
  /// The same stream reports a failed refresh of a session, which says nothing
  /// about a link.
  static bool isUnusableLink(Object error) => switch (error) {
    AuthPKCEGrantCodeExchangeError() => true,
    AuthSessionMissingException() ||
    AuthRetryableFetchException() ||
    AuthUnknownException() => false,
    // This device did not ask for the link, or has used it already.
    AuthException(code: null, statusCode: null) => true,
    AuthException(
      code: 'otp_expired' ||
          'flow_state_expired' ||
          'flow_state_not_found' ||
          'bad_code_verifier',
    ) ||
    AuthException(statusCode: 'otp_expired' || 'flow_state_expired') => true,
    _ => false,
  };

  static AuthFailure _ofCode(String? code, String? status) => switch (code) {
    // A return link carries this code when the person refuses. When the service
    // refuses, the same code comes with the reason in the status.
    'access_denied' when status == null => canceled,
    'access_denied' => _ofCode(status, null),
    'invalid_credentials' => wrongCredentials,
    'user_already_exists' || 'email_exists' => emailInUse,
    'email_address_invalid' || 'email_address_not_authorized' => emailRefused,
    'email_not_confirmed' ||
    'provider_email_needs_verification' => emailNotVerified,
    'over_request_rate_limit' || 'over_email_send_rate_limit' => rateLimited,
    'weak_password' => weakPassword,
    'same_password' => samePassword,
    'otp_expired' || 'flow_state_expired' || 'session_expired' => expiredLink,
    _ => status == '429' ? rateLimited : unknown,
  };
}
