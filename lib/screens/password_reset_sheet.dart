import 'package:flutter/material.dart';

import '../services/auth_message.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_modal.dart';
import '../widgets/labeled_field.dart';
import '../widgets/leave_guard.dart';
import '../widgets/modern_button.dart';
import '../widgets/sheet_frame.dart';

final RegExp _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

/// Says what an email field still needs, or null when it looks complete. The
/// account service does the real check.
String? emailFieldError(String email) => switch (email) {
  '' => 'Enter your email address.',
  _ when _emailPattern.hasMatch(email) => null,
  _ => 'Enter a complete email address, such as name@example.com.',
};

enum _EmailLink {
  passwordReset(
    title: 'Reset your password',
    action: 'Send reset link',
    condition: 'has an account',
    result: 'you will receive a link to reset your password',
  ),
  verification(
    title: 'Confirm your email address',
    action: 'Send a new link',
    condition: 'still needs to be confirmed',
    result: 'you will receive a new link',
  );

  const _EmailLink({
    required this.title,
    required this.action,
    required this.condition,
    required this.result,
  });

  final String title;
  final String action;

  /// When the service sends an email. It does not say whether it did.
  final String condition;
  final String result;
}

/// Asks for the address of the account and sends a link to reset the password.
///
/// [initialEmail] is the address already typed on the sign-in form. [send]
/// returns null once the request went out, or the message to show. The sheet
/// returns the address it sent to, or null when it was closed without sending.
Future<String?> showPasswordResetSheet(
  BuildContext context, {
  required String initialEmail,
  required Future<AuthMessage?> Function(String email) send,
}) => _showEmailLinkSheet(
  context,
  _EmailLink.passwordReset,
  initialEmail: initialEmail,
  send: send,
);

/// Asks for the address of a new account and sends a link to verify it. It
/// works like [showPasswordResetSheet].
Future<String?> showVerificationLinkSheet(
  BuildContext context, {
  required String initialEmail,
  required Future<AuthMessage?> Function(String email) send,
}) => _showEmailLinkSheet(
  context,
  _EmailLink.verification,
  initialEmail: initialEmail,
  send: send,
);

Future<String?> _showEmailLinkSheet(
  BuildContext context,
  _EmailLink link, {
  required String initialEmail,
  required Future<AuthMessage?> Function(String email) send,
}) => showAppSheet<String>(
  context: context,
  builder: (_) =>
      _EmailLinkSheet(link: link, initialEmail: initialEmail, send: send),
);

class _EmailLinkSheet extends StatefulWidget {
  final _EmailLink link;
  final String initialEmail;
  final Future<AuthMessage?> Function(String email) send;

  const _EmailLinkSheet({
    required this.link,
    required this.initialEmail,
    required this.send,
  });

  @override
  State<_EmailLinkSheet> createState() => _EmailLinkSheetState();
}

class _EmailLinkSheetState extends State<_EmailLinkSheet> {
  late final _controller = TextEditingController(text: widget.initialEmail);
  bool _isSending = false;
  String? _fieldError;
  AuthMessage? _failure;

  /// The address the link went to, once it is sent.
  String? _sentTo;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_isSending) return;
    final email = _controller.text.trim();
    final fieldError = emailFieldError(email);
    setState(() {
      _fieldError = fieldError;
      _failure = null;
      _isSending = fieldError == null;
    });
    if (fieldError != null) {
      HapticUtils.error();
      return;
    }
    // The keyboard would leave no room for the answer on a small phone.
    FocusManager.instance.primaryFocus?.unfocus();
    final failure = await widget.send(email);
    if (!mounted) return;
    failure == null ? HapticUtils.success() : HapticUtils.error();
    setState(() {
      _isSending = false;
      _failure = failure;
      if (failure == null) _sentTo = email;
    });
  }

  @override
  Widget build(BuildContext context) {
    final sentTo = _sentTo;
    if (sentTo != null) return _buildSent(context, sentTo);
    return LeaveGuard(
      changes: _controller,
      isChanged: () => _controller.text.trim() != widget.initialEmail,
      title: 'Close without sending?',
      message: "The link hasn't been sent.",
      discardLabel: 'Close',
      child: _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return SheetFrame(
      title: widget.link.title,
      action: ModernButton(
        text: widget.link.action,
        isLoading: _isSending,
        onPressed: _send,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Enter the email address associated with your account, and '
              "we'll send you a link.",
              style: textTheme.bodyLarge?.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: AppSpace.s6),
            LabeledField(
              label: 'Email',
              child: TextField(
                controller: _controller,
                // An address that is already filled in needs only a look.
                autofocus: widget.initialEmail.isEmpty,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [
                  AutofillHints.username,
                  AutofillHints.email,
                ],
                textInputAction: TextInputAction.send,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: (_) {
                  if (_fieldError == null && _failure == null) return;
                  setState(() {
                    _fieldError = null;
                    _failure = null;
                  });
                },
                onSubmitted: (_) => _send(),
                decoration: InputDecoration(
                  errorText: _fieldError,
                  errorMaxLines: 8,
                ),
              ),
            ),
            if (_failure case final failure?) ...[
              const SizedBox(height: AppSpace.s3),
              Semantics(
                liveRegion: true,
                child: Text(
                  '${failure.title}. ${failure.detail}',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSent(BuildContext context, String email) => SheetFrame(
    title: 'Check your email',
    showsClose: false,
    action: ModernButton(
      text: 'Back to sign-in',
      onPressed: () => Navigator.pop(context, email),
    ),
    child: SingleChildScrollView(
      child: Semantics(
        liveRegion: true,
        // The service does not say whether the address has an account, so
        // this text cannot say it either.
        child: Text(
          'If $email ${widget.link.condition}, ${widget.link.result}. Open it '
          'on this device.',
          style: Theme.of(
            context,
          ).textTheme.bodyLarge?.copyWith(color: context.colors.textSecondary),
        ),
      ),
    ),
  );
}
