import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';

import '../legal/legal_acceptance.dart';
import '../legal/legal_consent.dart';
import '../services/auth_failure.dart';
import '../services/auth_message.dart';
import '../services/cloud_backend_service.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart' show kTopFadeExtent;
import '../widgets/labeled_field.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/status_card.dart';
import 'password_reset_sheet.dart';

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

  static int _openCount = 0;

  /// Whether an account screen is open. It answers a link from an email, so
  /// nothing else has to.
  static bool get isOpen => _openCount > 0;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

enum _AuthMode { signUp, signIn }

class _AccountScreenState extends State<AccountScreen> {
  /// Widest the form grows on an iPad.
  static const double _maxWidth = 520;

  final singleton = Singleton();
  final _cloud = CloudBackendService();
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
  bool _hasLeft = false;
  bool _passwordVisible = false;
  String? _emailError;
  String? _passwordError;
  AuthMessage? _notice;

  /// Whether the person came here with a link that no longer works.
  bool _linkExpired = false;
  final GlobalKey _noticeKey = GlobalKey();

  bool get _isSignUp => _mode == _AuthMode.signUp;

  /// When the person agreed on this page. The answer is saved only with the
  /// sign-in it belongs to, so going back leaves none for someone else.
  DateTime? _agreedAt;

  bool get _hasConsent =>
      _agreedAt != null || LegalAcceptance.shared.allowsAccountStorage;

  @override
  void initState() {
    super.initState();
    AccountScreen._openCount += 1;
    singleton.accountLink.addListener(_onAccountLink);
    // The link can be older than this screen.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onAccountLink());
  }

  @override
  void dispose() {
    AccountScreen._openCount -= 1;
    singleton.accountLink.removeListener(_onAccountLink);
    // Without an answer here the account stays unused, and its session must
    // not stay behind.
    if (singleton.accountLink.value is VerifiedLink) {
      unawaited(_cloud.endSessionOnDevice());
    }
    if (_waitingForGoogle) singleton.cancelGoogleSignIn();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  /// Answers a link from an email in every state of this screen.
  void _onAccountLink() {
    // A running request calls this again when it ends.
    if (!mounted || _isLoading) return;
    final link = singleton.accountLink.value;
    if (link == null) {
      // The link belonged to the member of this device, whose backup was
      // paused. The account is in use again, so nothing is left to do here.
      if (singleton.hasFullAccount) _leave();
      return;
    }
    setState(() {
      _awaitingEmailVerification = false;
      _linkExpired = link is ExpiredLink;
      _notice = null;
    });
    switch (link) {
      case ExpiredLink():
        _cloud.clearAccountLink();
        HapticUtils.error();
      case VerifiedLink(:final profile):
        // Without the consent the form for it is on screen, and its answer
        // leads back here.
        if (_hasConsent) unawaited(_run(() => _finish(profile)));
    }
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
      _notice = null;
      _linkExpired = false;
    });
    try {
      await request();
    } catch (error) {
      _showFailure(AuthFailure.of(error));
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
        _onAccountLink();
      }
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
    final acceptance = LegalAcceptance.shared;
    final hadConsent = acceptance.hasHealthConsent;
    if (_agreedAt case final at?) {
      if (!acceptance.hasAcceptedTerms) await acceptance.acceptTerms(at: at);
      await acceptance.consentToHealthData(at: at);
    }
    if (singleton.accountLink.value is VerifiedLink) {
      _cloud.useVerifiedAccount(profile);
    }
    final typedEmail = _emailController.text.trim();
    final saved = await singleton.createOrSyncAuthenticatedUser(
      displayName: _accountName(profile),
      userEmail: profile.email ?? (typedEmail.isEmpty ? null : typedEmail),
      // An existing account keeps its name. Apple and Google also sign in to
      // one from the form for a new account.
      preferExistingName: true,
    );
    if (!saved) {
      // The session would make a guest look like a member whose records are
      // backed up, so it ends with the attempt.
      await _cloud.endSessionOnDevice();
      if (!hadConsent) await acceptance.withdraw(LegalConsent.healthData);
      if (mounted) setState(() => _mode = _AuthMode.signIn);
      _showNotice(
        singleton.signInFailure == AuthFailure.otherAccount
            ? AuthMessage.otherAccount
            : AuthMessage.notFinished,
      );
      return;
    }
    singleton.setFirstTime(false);
    if (mounted) _leave();
  }

  /// Closes the screen once, also when the end of the request asks again.
  void _leave() {
    if (_hasLeft) return;
    _hasLeft = true;
    HapticUtils.success();
    if (widget.onComplete != null) {
      widget.onComplete!();
    } else {
      Navigator.of(context).pop(true);
    }
  }

  /// Completes a sign-in, or explains why there is none.
  ///
  /// A sign-in that the person canceled has no failure and shows nothing,
  /// because the form they return to says enough.
  Future<void> _conclude(CloudAuthProfile? profile) async {
    if (profile != null) return _finish(profile);
    if (_cloud.lastAuthFailure case final failure?) _showFailure(failure);
  }

  Future<void> _signInWithApple() => _run(
    () async => _conclude(await singleton.signInWithApple()),
    withProvider: true,
  );

  Future<void> _signInWithGoogle() => _run(() async {
    setState(() => _waitingForGoogle = true);
    final CloudAuthProfile? profile;
    try {
      profile = await singleton.signInWithGoogle();
    } finally {
      if (mounted) setState(() => _waitingForGoogle = false);
    }
    await _conclude(profile);
  }, withProvider: true);

  bool _validateFields() {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    setState(() {
      _emailError = emailFieldError(email);
      // New accounts guard health data and need 8 characters. Sign-in accepts
      // the older 6 character passwords.
      _passwordError = switch (password.length) {
        < 8 when _isSignUp => 'Use at least 8 characters.',
        0 => 'Enter your password.',
        < 6 =>
          'Your password is at least 6 characters long. Check it and try '
              'again.',
        _ => null,
      };
      _notice = null;
    });
    final valid = _emailError == null && _passwordError == null;
    if (!valid) HapticUtils.error();
    return valid;
  }

  Future<void> _continueWithEmail() async {
    if (_isLoading || !_validateFields()) return;
    if (!singleton.isCloudConfigured) {
      _showNotice(AuthMessage.notAvailable);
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
      switch (_cloud.lastAuthFailure) {
        // The service answers a sign-up for an existing account in one of
        // these two ways. The panel is the same for both and for a new
        // account, so it does not reveal who uses this app.
        case AuthFailure.emailNotVerified:
        case AuthFailure.emailInUse when _isSignUp:
          if (mounted) setState(() => _awaitingEmailVerification = true);
        case AuthFailure.emailRefused:
          const message = AuthMessage.emailRefused;
          if (!mounted) return;
          setState(() => _emailError = '${message.title}. ${message.detail}');
          HapticUtils.error();
        default:
          await _conclude(profile);
      }
    });
  }

  void _switchMode() {
    if (_isLoading) return;
    HapticUtils.selectionClick();
    setState(() {
      _mode = _isSignUp ? _AuthMode.signIn : _AuthMode.signUp;
      _emailError = null;
      _passwordError = null;
      _notice = null;
      _awaitingEmailVerification = false;
      _linkExpired = false;
    });
  }

  void _showFailure(AuthFailure failure) =>
      _showNotice(AuthMessage.of(failure, isSignUp: _isSignUp));

  /// Shows [notice] above the form. The email and the password stay in their
  /// fields.
  void _showNotice(AuthMessage notice) {
    if (!mounted) return;
    setState(() => _notice = notice);
    HapticUtils.error();
    // The notice may be scrolled out of view.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _noticeKey.currentContext;
      if (context == null) return;
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _resendVerification() async {
    if (_isLoading) return;
    final email = _emailController.text.trim();
    if (email.isEmpty) return;
    setState(() {
      _isLoading = true;
      _notice = null;
    });
    final sent = await singleton.resendEmailVerification(email);
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (sent) {
      // The service sends nothing to an address that is verified already, and
      // it does not say so.
      showAppMessage(
        context,
        'If $email still needs to be verified, a new email is on its way.',
      );
    } else {
      final message = AuthMessage.emailNotSent(_cloud.lastAuthFailure);
      showAppMessage(context, '${message.title}. ${message.detail}');
      HapticUtils.error();
    }
    _onAccountLink();
  }

  Future<void> _requestVerificationLink() async {
    if (_isLoading) return;
    final sentTo = await showVerificationLinkSheet(
      context,
      initialEmail: _emailController.text.trim(),
      send: (email) async => await singleton.resendEmailVerification(email)
          ? null
          : AuthMessage.emailNotSent(_cloud.lastAuthFailure),
    );
    if (sentTo == null || !mounted) return;
    setState(() => _linkExpired = false);
    _emailController.text = sentTo;
  }

  Future<void> _resetPassword() async {
    if (_isLoading) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _emailError = null;
      _passwordError = null;
      _notice = null;
    });
    final sentTo = await showPasswordResetSheet(
      context,
      initialEmail: _emailController.text.trim(),
      send: (email) async => await singleton.requestPasswordReset(email)
          ? null
          : AuthMessage.emailNotSent(_cloud.lastAuthFailure),
    );
    if (sentTo == null || !mounted) return;
    // The person signs in with the same address after the reset.
    setState(() {
      _mode = _AuthMode.signIn;
      _awaitingEmailVerification = false;
      _linkExpired = false;
    });
    _emailController.text = sentTo;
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
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The way back stays in view above a long form.
                Padding(
                  padding: EdgeInsets.fromLTRB(side, AppSpace.s2, side, 0),
                  child: GlassIconButton(
                    icon: AppIcons.back,
                    tooltip: 'Go back',
                    onPressed:
                        widget.onBack ?? () => Navigator.of(context).maybePop(),
                  ),
                ),
                Expanded(
                  child: EdgeFade(
                    top: kTopFadeExtent,
                    topLength: kTopFadeExtent,
                    child: LayoutBuilder(
                      builder: (context, view) => SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(
                          side,
                          AppSpace.s6,
                          side,
                          MediaQuery.paddingOf(context).bottom +
                              AppSpace.section,
                        ),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        child: _buildContent(context, view.maxHeight),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    return widget.paintCanvas ? AmbientCanvas(child: page) : page;
  }

  Widget _buildContent(BuildContext context, double viewHeight) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final cloudReady = singleton.isCloudConfigured;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            _isSignUp ? 'Create an account' : 'Welcome back',
            style: textTheme.headlineLarge,
          ),
        ),
        const SizedBox(height: AppSpace.s2),
        Text(
          _isSignUp
              ? 'Back up your health records and participate in the '
                    'community. Any records already on this device will be '
                    'transferred to your account.'
              : 'Sign in to access your backed-up records. Any records already '
                    'on this device will be added to your account.',
          style: textTheme.bodyLarge?.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AppSpace.s6),
        if (_linkExpired) ...[
          _buildExpiredLink(),
          const SizedBox(height: AppSpace.s6),
        ],
        if (_awaitingEmailVerification)
          ..._buildVerification()
        else if (!cloudReady)
          const StatusCard(
            icon: AppIcons.cloudOff,
            title: "Accounts aren't available",
            lines: [
              'This version of ParkiWell does not support accounts. You can '
                  'use everything except the community, and your records are '
                  'stored on this device.',
            ],
          )
        else if (!_hasConsent) ...[
          if (singleton.accountLink.value is VerifiedLink) ...[
            const StatusCard(
              tone: StatusTone.done,
              title: 'One more step',
              lines: ['Read this and agree to finish signing in.'],
              isLive: true,
            ),
            const SizedBox(height: AppSpace.s6),
          ],
          // Every way to sign in uploads the records on this device, so the
          // answers come before the first of them is offered.
          AccountConsentForm(
            onAgreed: () {
              setState(() => _agreedAt = DateTime.now());
              _onAccountLink();
            },
          ),
        ] else ...[
          if (_notice case final notice?) ...[
            StatusCard(
              key: _noticeKey,
              tone: StatusTone.attention,
              title: notice.title,
              lines: [notice.detail],
              isLive: true,
            ),
            const SizedBox(height: AppSpace.tight),
          ],
          // One tap comes before typing, because typing is the harder task
          // with a tremor.
          if (_supportsAppleSignIn) ...[
            _buildAppleButton(),
            const SizedBox(height: AppSpace.s3),
          ],
          _buildGoogleButton(),
          if (_isLoading && _withProvider) ...[
            const SizedBox(height: AppSpace.s4),
            _buildProviderWait(),
          ],
          const SizedBox(height: AppSpace.s6),
          const _OrDivider(),
          const SizedBox(height: AppSpace.s6),
          _buildEmailForm(viewHeight),
        ],
        if (!_awaitingEmailVerification) ...[
          const SizedBox(height: AppSpace.s4),
          TextActionButton(
            text: _isSignUp
                ? 'I already have an account'
                : 'Create an account instead',
            onPressed: _isLoading ? null : _switchMode,
          ),
        ],
      ],
    );
  }

  Widget _buildEmailForm(double viewHeight) {
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LabeledField(
            label: 'Email',
            child: TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              // A password manager looks for a username.
              autofillHints: const [
                AutofillHints.username,
                AutofillHints.email,
              ],
              textInputAction: TextInputAction.next,
              autocorrect: false,
              enableSuggestions: false,
              scrollPadding: _fieldScrollPadding(viewHeight),
              onChanged: (_) {
                if (_emailError == null && _notice == null) return;
                setState(() {
                  _emailError = null;
                  _notice = null;
                });
              },
              decoration: InputDecoration(
                errorText: _emailError,
                errorMaxLines: 8,
              ),
            ),
          ),
          const SizedBox(height: AppSpace.tight),
          LabeledField(
            label: 'Password',
            // The error states the same requirement.
            help: _isSignUp && _passwordError == null
                ? 'Use at least 8 characters.'
                : null,
            child: TextField(
              controller: _passwordController,
              obscureText: !_passwordVisible,
              autofillHints: [
                _isSignUp ? AutofillHints.newPassword : AutofillHints.password,
              ],
              textInputAction: TextInputAction.done,
              autocorrect: false,
              enableSuggestions: false,
              scrollPadding: _fieldScrollPadding(viewHeight),
              onChanged: (_) {
                if (_passwordError == null && _notice == null) return;
                setState(() {
                  _passwordError = null;
                  _notice = null;
                });
              },
              onSubmitted: (_) => _continueWithEmail(),
              decoration: InputDecoration(
                errorText: _passwordError,
                errorMaxLines: 8,
                suffixIcon: IconButton(
                  tooltip: _passwordVisible ? 'Hide password' : 'Show password',
                  onPressed: () =>
                      setState(() => _passwordVisible = !_passwordVisible),
                  icon: Icon(_passwordVisible ? AppIcons.hide : AppIcons.show),
                ),
              ),
            ),
          ),
          if (!_isSignUp)
            Align(
              alignment: Alignment.centerRight,
              child: TextActionButton(
                text: 'Forgot password?',
                onPressed: _isLoading ? null : _resetPassword,
              ),
            ),
          SizedBox(height: _isSignUp ? AppSpace.s6 : AppSpace.s2),
          ModernButton(
            text: _isSignUp ? 'Create account' : 'Sign in',
            isLoading: _isLoading && !_withProvider,
            onPressed: _continueWithEmail,
          ),
        ],
      ),
    );
  }

  Widget _buildExpiredLink() => StatusCard(
    tone: StatusTone.attention,
    title: AuthMessage.linkExpired.title,
    lines: [AuthMessage.linkExpired.detail],
    actions: [
      ModernButton(
        text: 'Send a new verification link',
        isOutlined: true,
        onPressed: _requestVerificationLink,
      ),
      TextActionButton(text: 'Reset your password', onPressed: _resetPassword),
    ],
    isLive: true,
  );

  /// What to do while the address still needs to be verified.
  ///
  /// A sign-up shows the same words for a new address and for one that has an
  /// account, and both find their way from here.
  List<Widget> _buildVerification() {
    final email = _emailController.text.trim();
    return [
      StatusCard(
        icon: AppIcons.mail,
        title: 'Check your email',
        lines: [
          _isSignUp
              ? 'If $email is new to ParkiWell, we sent a link to it. Open the '
                    'link on this device to finish creating your account.'
              : 'Your email address still needs to be verified. Open the link '
                    'we sent to $email on this device to finish signing in.',
        ],
        actions: [
          ModernButton(
            text: 'Send the email again',
            isOutlined: true,
            isLoading: _isLoading,
            onPressed: _resendVerification,
          ),
        ],
        isLive: true,
      ),
      const SizedBox(height: AppSpace.s6),
      if (_isSignUp) ...[
        Text(
          'If you already have an account with this address, sign in or reset '
          'your password instead.',
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        const SizedBox(height: AppSpace.s4),
        ModernButton(text: 'Sign in', isOutlined: true, onPressed: _switchMode),
        const SizedBox(height: AppSpace.s2),
        TextActionButton(
          text: 'Reset your password',
          onPressed: _isLoading ? null : _resetPassword,
        ),
      ] else
        TextActionButton(
          text: 'Back to sign-in',
          onPressed: _isLoading
              ? null
              : () => setState(() => _awaitingEmailVerification = false),
        ),
    ];
  }

  /// The space the scroll view keeps clear around the caret of a focused
  /// field.
  ///
  /// The top value keeps the label and its help in view. What remains of
  /// [viewHeight] goes below the caret, for the next field and the primary
  /// button.
  EdgeInsets _fieldScrollPadding(double viewHeight) {
    // The label, its help, and the upper half of the field, in units of the
    // body text. The help takes more lines at large text.
    final text = MediaQuery.textScalerOf(context).scale(16);
    final label = text * (usesLargeText(context) ? 5.5 : 3.5) + 32;
    final caret = text * 1.5;
    return EdgeInsets.fromLTRB(
      20,
      math.min(label, math.max(20, viewHeight - caret - 20)),
      20,
      (viewHeight - label - caret - 8).clamp(20.0, 320.0),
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
              textScaler: buttonTextScaler(context),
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
                ? 'Finish signing in with Google. You will return to ParkiWell '
                      'automatically.'
                : 'Signing in…',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ),
        if (_waitingForGoogle)
          TextActionButton(
            text: 'Cancel',
            onPressed: singleton.cancelGoogleSignIn,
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
              textScaler: buttonTextScaler(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Expanded(child: Divider()),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.s4),
          child: Text('or', style: Theme.of(context).textTheme.bodyMedium),
        ),
        const Expanded(child: Divider()),
      ],
    );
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
