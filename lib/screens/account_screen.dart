import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';

import '../legal/legal_consent.dart';
import '../services/cloud_backend_service.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';

/// Creates an account or signs in to one.
///
/// Setup, Settings, and Community open this screen. A person who already
/// uses ParkiWell without an account keeps their records: they upload once
/// the account exists.
class AccountScreen extends StatefulWidget {
  final bool startInSignIn;

  /// The name given during setup. Null uses the saved profile name.
  final String? displayName;

  /// Runs after a successful sign-in or sign-up. Null pops the route with
  /// the result true.
  final VoidCallback? onComplete;
  final VoidCallback? onBack;

  /// False when the host already paints a backdrop behind this screen.
  final bool paintCanvas;

  const AccountScreen({
    super.key,
    this.startInSignIn = false,
    this.displayName,
    this.onComplete,
    this.onBack,
    this.paintCanvas = true,
  });

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

enum _AuthMode { signUp, signIn }

class _AccountScreenState extends State<AccountScreen> {
  /// Widest the form grows on an iPad.
  static const double _maxWidth = 520;

  static final _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  final singleton = Singleton();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  late _AuthMode _mode = widget.startInSignIn
      ? _AuthMode.signIn
      : _AuthMode.signUp;
  bool _isLoading = false;
  bool _waitingForGoogle = false;

  /// Whether the current request came from an Apple or Google button.
  bool _withProvider = false;
  bool _awaitingEmailVerification = false;
  bool _passwordVisible = false;
  String? _emailError;
  String? _passwordError;
  String? _stageErrorMessage;
  final GlobalKey _errorKey = GlobalKey();
  StreamSubscription<CloudAuthProfile>? _verifiedSignInSubscription;

  bool get _isSignUp => _mode == _AuthMode.signUp;

  @override
  void initState() {
    super.initState();
    if (singleton.isCloudConfigured) {
      _verifiedSignInSubscription = singleton.cloudVerifiedSignIns.listen(
        _onVerifiedSignIn,
      );
    }
  }

  @override
  void dispose() {
    _verifiedSignInSubscription?.cancel();
    if (_waitingForGoogle) singleton.cancelGoogleSignIn();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _onVerifiedSignIn(CloudAuthProfile profile) async {
    if (!mounted || !_awaitingEmailVerification) return;
    setState(() => _awaitingEmailVerification = false);
    await _run(() => _finish(profile));
  }

  /// Runs one account request with the loading state and one error path.
  Future<void> _run(
    Future<void> Function() request, {
    bool withProvider = false,
  }) async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _withProvider = withProvider;
      _stageErrorMessage = null;
    });
    try {
      await request();
    } catch (error) {
      _showError(_friendlyAuthMessage(error));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// The name to store with a new account: the one given in setup, the
  /// saved one, or the one the sign-in provider reports.
  String _accountName(CloudAuthProfile profile) {
    final given = widget.displayName?.trim() ?? '';
    if (given.isNotEmpty) return given;
    if (singleton.hasPersonalName) return singleton.name;
    final provided = profile.fullName?.trim() ?? '';
    if (provided.isNotEmpty) return provided;
    final email = profile.email?.trim() ?? '';
    return email.contains('@') ? email.split('@').first : '';
  }

  Future<void> _finish(CloudAuthProfile profile) async {
    final typedEmail = _emailController.text.trim();
    final saved = await singleton.createOrSyncAuthenticatedUser(
      displayName: _accountName(profile),
      userEmail: profile.email ?? (typedEmail.isEmpty ? null : typedEmail),
      // An existing account keeps the name it was created with.
      preferExistingName: !_isSignUp,
    );
    if (!saved) throw Exception('Unable to complete account sync.');
    singleton.setFirstTime(false);
    HapticUtils.success();
    if (!mounted) return;
    if (widget.onComplete != null) {
      widget.onComplete!();
    } else {
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _signInWithApple() => _run(() async {
    final profile = await singleton.signInWithApple();
    // Null also covers a person who closes the Apple sheet.
    if (profile != null) await _finish(profile);
  }, withProvider: true);

  Future<void> _signInWithGoogle() => _run(() async {
    setState(() => _waitingForGoogle = true);
    final CloudAuthProfile? profile;
    try {
      profile = await singleton.signInWithGoogle();
    } finally {
      if (mounted) setState(() => _waitingForGoogle = false);
    }
    if (profile != null) {
      await _finish(profile);
      return;
    }
    // Null with no error means that the person cancelled.
    final error = singleton.lastCloudError;
    if (error != null) throw Exception(error);
  }, withProvider: true);

  bool _validateFields() {
    // New accounts guard health data and need 8 characters. Sign-in accepts
    // the older 6 character passwords.
    final minimum = _isSignUp ? 8 : 6;
    setState(() {
      _emailError = _emailPattern.hasMatch(_emailController.text.trim())
          ? null
          : 'Enter a valid email address.';
      _passwordError = _passwordController.text.length >= minimum
          ? null
          : 'Use at least $minimum characters.';
      _stageErrorMessage = null;
    });
    final valid = _emailError == null && _passwordError == null;
    if (!valid) HapticUtils.error();
    return valid;
  }

  Future<void> _continueWithEmail() async {
    if (_isLoading || !_validateFields()) return;
    if (!singleton.isCloudConfigured) {
      _showError('Accounts are not available right now. Try again later.');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    await _run(() async {
      final profile = _isSignUp
          ? await singleton.signUpWithEmailPassword(
              email: email,
              password: password,
            )
          : await singleton.signInWithEmailPassword(
              email: email,
              password: password,
            );
      if (profile != null) {
        await _finish(profile);
        return;
      }
      final error = singleton.lastCloudError ?? 'Sign in failed.';
      if (_isSignUp && error.toLowerCase().contains('verification link')) {
        setState(() => _awaitingEmailVerification = true);
        return;
      }
      throw Exception(error);
    });
  }

  void _switchMode() {
    HapticUtils.selectionClick();
    setState(() {
      _mode = _isSignUp ? _AuthMode.signIn : _AuthMode.signUp;
      _emailError = null;
      _passwordError = null;
      _stageErrorMessage = null;
      _awaitingEmailVerification = false;
    });
  }

  String _friendlyAuthMessage(Object error) {
    final text = error.toString().toLowerCase();
    if (text.contains('cancelled') ||
        text.contains('canceled') ||
        text.contains('denied')) {
      return 'Sign in was cancelled.';
    }
    if (text.contains('invalid login') ||
        text.contains('invalid credentials') ||
        text.contains('wrong password')) {
      return 'Email or password is incorrect.';
    }
    if (text.contains('already registered') ||
        text.contains('already exists')) {
      return 'This email is already registered. Try signing in.';
    }
    if (text.contains('verification link') ||
        text.contains('check your email') ||
        text.contains('email confirmation')) {
      return 'Check your email for a verification link, then sign in.';
    }
    if (text.contains('network') || text.contains('connection')) {
      return 'No internet connection. Please try again.';
    }
    if (text.contains('cloud') && text.contains('config')) {
      return 'Sign in is not available right now. Please try again later.';
    }
    return 'That did not work. Please try again.';
  }

  /// Shows [message] in the theme snack bar. Every snack bar has the same
  /// colors, so [icon] is what tells an error from a notice.
  void _showSnackBar(IconData icon, String message) {
    final foreground = Theme.of(context).snackBarTheme.contentTextStyle?.color;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: <Widget>[
              Icon(icon, size: 22, color: foreground),
              const SizedBox(width: 12),
              Expanded(child: Text(message)),
            ],
          ),
        ),
      );
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() => _stageErrorMessage = message);
    HapticUtils.error();
    // The notice is above the form and may be scrolled out of view.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final notice = _errorKey.currentContext;
      if (notice == null) return;
      Scrollable.ensureVisible(
        notice,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        duration: MediaQuery.disableAnimationsOf(notice)
            ? Duration.zero
            : const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _showNotice(String message) {
    if (!mounted) return;
    _showSnackBar(AppIcons.info, message);
  }

  Future<void> _resendVerification() async {
    if (_isLoading) return;
    final email = _emailController.text.trim();
    if (email.isEmpty) return;
    setState(() {
      _isLoading = true;
      _stageErrorMessage = null;
    });
    final sent = await singleton.resendEmailVerification(email);
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (sent) {
      _showNotice('A new verification link was sent to $email.');
    } else {
      _showError(
        'We could not resend the link. Check your connection and try again.',
      );
    }
  }

  Future<void> _requestPasswordReset() async {
    if (_isLoading) return;
    final email = _emailController.text.trim();
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      setState(() => _emailError = 'Enter your email to reset your password.');
      HapticUtils.error();
      return;
    }
    if (!singleton.isCloudConfigured) {
      _showError('Password recovery is not available right now.');
      return;
    }

    setState(() {
      _isLoading = true;
      _stageErrorMessage = null;
      _emailError = null;
    });
    final sent = await singleton.requestPasswordReset(email);
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (sent) {
      _showNotice(
        'If an account exists for $email, a password recovery link is on its way.',
      );
    } else {
      _showError(
        'We could not send a recovery link. Check your connection and try again.',
      );
    }
  }

  /// Sign in with Apple is shown only on Apple platforms, where App Store
  /// Guideline 4.8 requires it whenever a third-party login is offered.
  bool get _supportsAppleSignIn =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  Widget build(BuildContext context) {
    final page = Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final side = math.max(
              AppSpace.gutter,
              (box.maxWidth - _maxWidth) / 2,
            );
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                side,
                8,
                side,
                MediaQuery.paddingOf(context).bottom + AppSpace.section,
              ),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: _buildContent(context),
            );
          },
        ),
      ),
    );
    return widget.paintCanvas ? AmbientCanvas(child: page) : page;
  }

  Widget _buildContent(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final cloudReady = singleton.isCloudConfigured;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: GlassIconButton(
            icon: AppIcons.back,
            tooltip: 'Go back',
            onPressed: widget.onBack ?? () => Navigator.of(context).maybePop(),
          ),
        ),
        const SizedBox(height: 28),
        Semantics(
          header: true,
          child: Text(
            _isSignUp ? 'Create your account' : 'Welcome back',
            style: textTheme.headlineLarge,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          _isSignUp
              ? 'An account backs up your records and opens the community. '
                    'Everything already on this phone comes with you.'
              : 'Sign in to bring your records to this phone.',
          style: textTheme.bodyLarge?.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: 32),
        if (_awaitingEmailVerification)
          _buildVerificationPanel()
        else if (!cloudReady)
          _buildUnavailable()
        else ...[
          if (_stageErrorMessage != null) ...[
            Semantics(
              key: _errorKey,
              liveRegion: true,
              container: true,
              child: _Notice(
                icon: AppIcons.warning,
                iconColor: colors.error,
                message: _stageErrorMessage!,
              ),
            ),
            const SizedBox(height: AppSpace.tight),
          ],
          // One tap comes before typing, because typing is the harder task
          // with a tremor.
          if (_supportsAppleSignIn) ...[
            _buildAppleButton(),
            const SizedBox(height: 12),
          ],
          _buildGoogleButton(),
          if (_isLoading && _withProvider) ...[
            const SizedBox(height: 16),
            _buildProviderWait(),
          ],
          const SizedBox(height: 28),
          _OrDivider(color: colors.divider, textColor: colors.textTertiary),
          const SizedBox(height: 28),
          _buildEmailForm(),
        ],
        const SizedBox(height: 20),
        Center(
          child: TextButton(
            onPressed: _isLoading ? null : _switchMode,
            child: Text(
              _isSignUp
                  ? 'I already have an account'
                  : 'Create an account instead',
            ),
          ),
        ),
        if (cloudReady) ...[const SizedBox(height: 12), const LegalConsent()],
      ],
    );
  }

  Widget _buildEmailForm() {
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.next,
            autocorrect: false,
            enableSuggestions: false,
            scrollPadding: _fieldScrollPadding(),
            onChanged: (_) {
              if (_emailError == null && _stageErrorMessage == null) return;
              setState(() => _emailError = _stageErrorMessage = null);
            },
            decoration: InputDecoration(
              labelText: 'Email',
              hintText: 'you@example.com',
              errorText: _emailError,
              errorMaxLines: 3,
            ),
          ),
          const SizedBox(height: AppSpace.tight),
          TextField(
            controller: _passwordController,
            obscureText: !_passwordVisible,
            autofillHints: [
              _isSignUp ? AutofillHints.newPassword : AutofillHints.password,
            ],
            textInputAction: TextInputAction.done,
            autocorrect: false,
            enableSuggestions: false,
            scrollPadding: _fieldScrollPadding(),
            onChanged: (_) {
              if (_passwordError == null && _stageErrorMessage == null) return;
              setState(() => _passwordError = _stageErrorMessage = null);
            },
            onSubmitted: (_) => _continueWithEmail(),
            decoration: InputDecoration(
              labelText: 'Password',
              helperText: _isSignUp ? 'At least 8 characters' : null,
              errorText: _passwordError,
              errorMaxLines: 3,
              suffixIcon: IconButton(
                tooltip: _passwordVisible ? 'Hide password' : 'Show password',
                onPressed: () =>
                    setState(() => _passwordVisible = !_passwordVisible),
                icon: Icon(_passwordVisible ? AppIcons.hide : AppIcons.show),
              ),
            ),
          ),
          if (!_isSignUp)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _isLoading ? null : _requestPasswordReset,
                child: const Text('Forgot password?'),
              ),
            ),
          SizedBox(height: _isSignUp ? 24 : 8),
          ModernButton(
            text: _isSignUp ? 'Create account' : 'Sign in',
            isLoading: _isLoading && !_withProvider,
            onPressed: _continueWithEmail,
          ),
        ],
      ),
    );
  }

  Widget _buildUnavailable() {
    return _Notice(
      icon: AppIcons.cloudOff,
      iconColor: context.colors.info,
      title: 'Accounts are not available',
      message:
          'This version of ParkiWell has no account service. Everything '
          'except the community works without one, and your records stay on '
          'this phone.',
    );
  }

  Widget _buildVerificationPanel() {
    final email = _emailController.text.trim();
    return Semantics(
      liveRegion: true,
      container: true,
      label: 'Verification email sent to $email',
      child: _Notice(
        icon: AppIcons.mail,
        iconColor: context.colors.info,
        title: 'Check your inbox',
        message:
            'Open the link sent to $email. ParkiWell finishes setup when you '
            'return.',
        action: TextButton(
          onPressed: _isLoading ? null : _resendVerification,
          child: const Text('Send the email again'),
        ),
      ),
    );
  }

  /// The space the scroll view keeps clear around the caret of a focused
  /// field.
  ///
  /// The bottom value brings the fields below and the primary button above
  /// the keyboard when a field takes focus. It shrinks on a short viewport
  /// so the caret itself always stays in view.
  EdgeInsets _fieldScrollPadding() {
    final visibleHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom -
        MediaQuery.paddingOf(context).top;
    return EdgeInsets.fromLTRB(
      20,
      20,
      20,
      (visibleHeight - 120).clamp(20.0, 320.0),
    );
  }

  Widget _buildAppleButton() {
    // Apple's guidelines fix the colors of this button. White with black
    // content is the approved form for a light canvas when outlined and
    // for a dark canvas as it is. The button is no smaller than the other
    // sign-in options.
    return OutlinedButton(
      onPressed: _isLoading ? null : _signInWithApple,
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        disabledForegroundColor: Colors.black54,
        minimumSize: const Size.fromHeight(AppSpace.control),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(Icons.apple, size: 24),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              _mode == _AuthMode.signUp
                  ? 'Sign up with Apple'
                  : 'Sign in with Apple',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  /// What happens after a tap on Apple or Google. The Google page covers it,
  /// so Cancel is for a person who closes that page early.
  Widget _buildProviderWait() {
    return Column(
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            _waitingForGoogle
                ? 'Waiting for Google. You come back here when you finish.'
                : 'Signing you in.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ),
        if (_waitingForGoogle)
          TextButton(
            onPressed: singleton.cancelGoogleSignIn,
            child: const Text('Cancel'),
          ),
      ],
    );
  }

  Widget _buildGoogleButton() {
    return OutlinedButton(
      onPressed: _isLoading ? null : _signInWithGoogle,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(AppSpace.control),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const CustomPaint(size: Size.square(22), painter: _GoogleGPainter()),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              _mode == _AuthMode.signUp
                  ? 'Sign up with Google'
                  : 'Sign in with Google',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

class _OrDivider extends StatelessWidget {
  final Color color;
  final Color textColor;

  const _OrDivider({required this.color, required this.textColor});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Divider(color: color)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Text(
            'or use email',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: textColor),
          ),
        ),
        Expanded(child: Divider(color: color)),
      ],
    );
  }
}

/// A short status message: an icon, the text, and an optional [action]
/// below the text.
class _Notice extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String? title;
  final String message;

  /// A text button. The left inset lines its label up with [message].
  final Widget? action;

  const _Notice({
    required this.icon,
    required this.iconColor,
    required this.message,
    this.title,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(icon, size: 24, color: iconColor),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (title != null) ...<Widget>[
                    Text(title!, style: textTheme.titleMedium),
                    const SizedBox(height: 4),
                  ],
                  Text(
                    message,
                    style: textTheme.bodyMedium?.copyWith(
                      color: title == null
                          ? colors.textPrimary
                          : colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (action != null)
          Padding(
            padding: const EdgeInsets.only(left: 20, top: 8),
            child: action,
          ),
      ],
    );

    return GlassSurface(padding: const EdgeInsets.all(24), child: content);
  }
}

/// The four-color Google mark, drawn from the official path data so the
/// sign-in button follows Google's branding guidelines.
class _GoogleGPainter extends CustomPainter {
  const _GoogleGPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 18;
    canvas.drawPath(
      Path()
        ..moveTo(17.64 * s, 9.20 * s)
        ..cubicTo(17.64 * s, 8.56 * s, 17.58 * s, 7.95 * s, 17.48 * s, 7.36 * s)
        ..lineTo(9.00 * s, 7.36 * s)
        ..lineTo(9.00 * s, 10.84 * s)
        ..lineTo(13.84 * s, 10.84 * s)
        ..cubicTo(
          13.63 * s,
          11.97 * s,
          13.00 * s,
          12.92 * s,
          12.04 * s,
          13.56 * s,
        )
        ..lineTo(12.04 * s, 15.82 * s)
        ..lineTo(14.96 * s, 15.82 * s)
        ..cubicTo(
          16.67 * s,
          14.25 * s,
          17.64 * s,
          11.94 * s,
          17.64 * s,
          9.20 * s,
        )
        ..close(),
      Paint()..color = const Color(0xFF4285F4),
    );
    canvas.drawPath(
      Path()
        ..moveTo(9.00 * s, 18.00 * s)
        ..cubicTo(
          11.43 * s,
          18.00 * s,
          13.47 * s,
          17.20 * s,
          14.96 * s,
          15.82 * s,
        )
        ..lineTo(12.04 * s, 13.56 * s)
        ..cubicTo(
          11.24 * s,
          14.10 * s,
          10.20 * s,
          14.42 * s,
          9.00 * s,
          14.42 * s,
        )
        ..cubicTo(6.66 * s, 14.42 * s, 4.68 * s, 12.84 * s, 3.97 * s, 10.72 * s)
        ..lineTo(0.96 * s, 10.72 * s)
        ..lineTo(0.96 * s, 13.05 * s)
        ..cubicTo(2.44 * s, 15.98 * s, 5.48 * s, 18.00 * s, 9.00 * s, 18.00 * s)
        ..close(),
      Paint()..color = const Color(0xFF34A853),
    );
    canvas.drawPath(
      Path()
        ..moveTo(3.97 * s, 10.72 * s)
        ..cubicTo(3.79 * s, 10.18 * s, 3.69 * s, 9.60 * s, 3.69 * s, 9.00 * s)
        ..cubicTo(3.69 * s, 8.40 * s, 3.79 * s, 7.82 * s, 3.97 * s, 7.28 * s)
        ..lineTo(3.97 * s, 4.95 * s)
        ..lineTo(0.96 * s, 4.95 * s)
        ..cubicTo(0.35 * s, 6.17 * s, 0.00 * s, 7.55 * s, 0.00 * s, 9.00 * s)
        ..cubicTo(0.00 * s, 10.45 * s, 0.35 * s, 11.83 * s, 0.96 * s, 13.05 * s)
        ..lineTo(3.97 * s, 10.72 * s)
        ..close(),
      Paint()..color = const Color(0xFFFBBC05),
    );
    canvas.drawPath(
      Path()
        ..moveTo(9.00 * s, 3.58 * s)
        ..cubicTo(10.32 * s, 3.58 * s, 11.50 * s, 4.03 * s, 12.44 * s, 4.93 * s)
        ..lineTo(15.02 * s, 2.35 * s)
        ..cubicTo(13.46 * s, 0.90 * s, 11.42 * s, 0.00 * s, 9.00 * s, 0.00 * s)
        ..cubicTo(5.48 * s, 0.00 * s, 2.44 * s, 2.02 * s, 0.96 * s, 4.95 * s)
        ..lineTo(3.97 * s, 7.28 * s)
        ..cubicTo(4.68 * s, 5.16 * s, 6.66 * s, 3.58 * s, 9.00 * s, 3.58 * s)
        ..close(),
      Paint()..color = const Color(0xFFEA4335),
    );
  }

  @override
  bool shouldRepaint(covariant _GoogleGPainter oldDelegate) => false;
}
