import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/auth/accounts_api.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/theme/songnest_theme.dart';

enum _AuthMode { signup, login }

enum _AuthStep { email, password, confirmPassword }

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key, this.onSuccess});

  final VoidCallback? onSuccess;

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen>
    with SingleTickerProviderStateMixin {
  _AuthMode _mode = _AuthMode.signup;
  _AuthStep _step = _AuthStep.email;

  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  final _passwordFocus = FocusNode();
  final _confirmFocus = FocusNode();

  bool _showPassword = false;
  bool _showConfirm = false;

  // Modal state.
  _ModalStatus _modalStatus = _ModalStatus.closed;
  String _modalError = '';

  bool get _isEmailValid =>
      RegExp(r'\S+@\S+\.\S+').hasMatch(_emailCtrl.text.trim());
  bool get _isPasswordValid => _passwordCtrl.text.length >= 8;
  bool get _isConfirmValid => _confirmCtrl.text.length >= 8;

  void _goToPassword() {
    if (!_isEmailValid) return;
    setState(() => _step = _AuthStep.password);
    Future.delayed(const Duration(milliseconds: 400), () {
      if (mounted) _passwordFocus.requestFocus();
    });
  }

  void _goToConfirmOrSubmit() {
    if (!_isPasswordValid) return;
    if (_mode == _AuthMode.login) {
      _doSubmit();
    } else {
      setState(() => _step = _AuthStep.confirmPassword);
      Future.delayed(const Duration(milliseconds: 400), () {
        if (mounted) _confirmFocus.requestFocus();
      });
    }
  }

  void _goBack() {
    if (_step == _AuthStep.confirmPassword) {
      setState(() {
        _step = _AuthStep.password;
        _confirmCtrl.clear();
      });
    } else if (_step == _AuthStep.password) {
      setState(() => _step = _AuthStep.email);
    }
  }

  Future<void> _doOAuthSignIn(String provider) async {
    if (_modalStatus != _ModalStatus.closed) return;
    setState(() => _modalStatus = _ModalStatus.loading);

    try {
      final api = ref.read(accountsApiProvider);
      final TokenPair pair;

      if (provider == 'google') {
        pair = await _doGoogleNativeSignIn(api);
      } else {
        pair = await _doWebCallbackSignIn(api, provider);
      }

      await ref.read(authProvider.notifier).completeOAuthLogin(pair);
      if (!mounted) return;
      setState(() => _modalStatus = _ModalStatus.success);
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (mounted) widget.onSuccess?.call();
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      if (e.code == 'CANCELED' || e.code == 'sign_in_canceled') {
        setState(() {
          _modalStatus = _ModalStatus.closed;
          _modalError = '';
        });
        return;
      }
      setState(() {
        _modalStatus = _ModalStatus.error;
        _modalError = e.message ?? '$provider sign-in failed — try again.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _modalStatus = _ModalStatus.error;
        _modalError = e is AccountsApiException ? e.message : '$e';
      });
    }
  }

  /// Native Google Sign-In via the Android SDK — uses the Android OAuth
  /// client (package name + SHA-1), no redirect URI needed.
  ///
  /// The Web client ID is required by Google Play Services internally for
  /// the token exchange, even though the app uses the Android client type.
  /// Pass it at build time: `--dart-define=GOOGLE_SERVER_CLIENT_ID=...`
  static const _googleServerClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
  );

  Future<TokenPair> _doGoogleNativeSignIn(AccountsApi api) async {
    if (_googleServerClientId.isEmpty) {
      throw const AccountsApiException(
        'Google sign-in is not configured — missing server client ID',
      );
    }
    final googleSignIn = GoogleSignIn(
      serverClientId: _googleServerClientId,
      scopes: ['email', 'openid', 'profile'],
    );
    final account = await googleSignIn.signIn();
    if (account == null) {
      // User cancelled the picker.
      throw PlatformException(code: 'sign_in_canceled');
    }
    final auth = await account.authentication;
    final accessToken = auth.accessToken;
    if (accessToken == null || accessToken.isEmpty) {
      throw const AccountsApiException('Google sign-in failed — no token');
    }
    // Send the Google access token to the backend; it verifies with
    // Google's userinfo endpoint and returns Songnest tokens.
    return api.loginWithGoogleToken(accessToken);
  }

  /// Server-side web-callback flow (GitHub): the server receives the
  /// provider redirect, exchanges the code, and bounces back with tokens
  /// in a URL fragment.
  Future<TokenPair> _doWebCallbackSignIn(
    AccountsApi api,
    String provider,
  ) async {
    final authorizeUrl = await api.startOAuth(provider);

    final resultUrl = await FlutterWebAuth2.authenticate(
      url: authorizeUrl,
      callbackUrlScheme: 'songnest',
    );

    // Parse tokens from the URL fragment.
    final uri = Uri.parse(resultUrl);
    final fragment = uri.fragment;
    if (fragment.isEmpty) {
      throw AccountsApiException('Invalid $provider response');
    }
    final fragmentParams = Uri.splitQueryString(fragment);
    final authJson = fragmentParams['songnest_auth'];
    if (authJson == null || authJson.isEmpty) {
      throw AccountsApiException('Invalid $provider response');
    }
    return TokenPair.fromJson(
      jsonDecode(authJson) as Map<String, dynamic>,
    );
  }

  void _handleConfirmSubmit() {
    if (_modalStatus != _ModalStatus.closed) return;
    if (_passwordCtrl.text != _confirmCtrl.text) {
      setState(() {
        _modalStatus = _ModalStatus.error;
        _modalError = 'Passwords do not match!';
      });
      return;
    }
    _doSubmit();
  }

  Future<void> _doSubmit() async {
    if (_modalStatus != _ModalStatus.closed) return;
    setState(() => _modalStatus = _ModalStatus.loading);

    try {
      final email = _emailCtrl.text.trim();
      final password = _passwordCtrl.text;
      final authCtrl = ref.read(authProvider.notifier);
      if (_mode == _AuthMode.signup) {
        await authCtrl.signUp(email, password);
      } else {
        await authCtrl.signIn(email, password);
      }
      if (!mounted) return;
      setState(() => _modalStatus = _ModalStatus.success);
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (mounted) widget.onSuccess?.call();
      });
    } catch (e) {
      if (!mounted) return;
      final msg = e is AccountsApiException
          ? e.message
          : 'Something went wrong — try again.';
      setState(() {
        _modalStatus = _ModalStatus.error;
        _modalError = msg;
      });
    }
  }

  void _closeModal() {
    setState(() {
      _modalStatus = _ModalStatus.closed;
      _modalError = '';
    });
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    _passwordFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final mq = MediaQuery.of(context);

    return Scaffold(
      backgroundColor: c.background,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          // Gradient background.
          Positioned.fill(child: _GradientBackground(colors: c)),

          // Brand logo.
          Positioned(
            top: mq.padding.top + 12,
            left: 0,
            right: 0,
            child: Center(
              child: Image.asset(
                'assets/images/songnest_logo.png',
                width: 32,
                height: 32,
              ),
            ),
          ),

          // Main form.
          Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                24,
                mq.padding.top + 60,
                24,
                mq.padding.bottom + 24,
              ),
              child: IgnorePointer(
                ignoring: _modalStatus != _ModalStatus.closed,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildStepContent(c),
                    const SizedBox(height: 32),
                    _buildForm(c),
                    const SizedBox(height: 24),
                    _buildModeToggle(c),
                  ],
                ),
              ),
            ),
          ),

          // Status overlay.
          if (_modalStatus != _ModalStatus.closed)
            _buildModal(c),
        ],
      ),
    );
  }

  Widget _buildStepContent(SongnestColors c) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: switch (_step) {
        _AuthStep.email => Column(
            key: const ValueKey('email-title'),
            children: [
              Text(
                'Get started with Us',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w300,
                  letterSpacing: -0.5,
                  color: c.foreground,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Continue with',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: c.mutedForeground,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _OAuthButton(
                    label: 'Google',
                    icon: Icons.g_mobiledata_rounded,
                    onPressed: () => _doOAuthSignIn('google'),
                    colors: c,
                  ),
                  const SizedBox(width: 12),
                  _OAuthButton(
                    label: 'GitHub',
                    icon: Icons.code_rounded,
                    onPressed: () => _doOAuthSignIn('github'),
                    colors: c,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(child: Divider(color: c.border)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      'OR',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: c.mutedForeground,
                      ),
                    ),
                  ),
                  Expanded(child: Divider(color: c.border)),
                ],
              ),
            ],
          ),
        _AuthStep.password => Column(
            key: const ValueKey('password-title'),
            children: [
              Text(
                _mode == _AuthMode.login
                    ? 'Welcome Back'
                    : 'Create your password',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w300,
                  letterSpacing: -0.5,
                  color: c.foreground,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _mode == _AuthMode.login
                    ? 'Enter your password to sign in.'
                    : 'Your password must be at least 8 characters long.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: c.mutedForeground,
                ),
              ),
            ],
          ),
        _AuthStep.confirmPassword => Column(
            key: const ValueKey('confirm-title'),
            children: [
              Text(
                'One Last Step',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w300,
                  letterSpacing: -0.5,
                  color: c.foreground,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Confirm your password to continue',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: c.mutedForeground,
                ),
              ),
            ],
          ),
      },
    );
  }

  Widget _buildForm(SongnestColors c) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: switch (_step) {
        _AuthStep.email => _GlassInputRow(
            key: const ValueKey('email-input'),
            child: Row(
              children: [
                const SizedBox(width: 14),
                Icon(LucideIcons.mail, size: 20, color: c.foreground.withValues(alpha: 0.8)),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    onSubmitted: (_) => _goToPassword(),
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(color: c.foreground),
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      hintText: 'Email',
                      hintStyle: TextStyle(
                          color: c.foreground.withValues(alpha: 0.6)),
                    ),
                  ),
                ),
                if (_isEmailValid)
                  _ArrowButton(onPressed: _goToPassword, colors: c),
              ],
            ),
          ),
        _AuthStep.password => Column(
            key: const ValueKey('password-input'),
            children: [
              // Email label (read-only).
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 14, bottom: 6),
                  child: Text(
                    'Email',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: c.mutedForeground,
                    ),
                  ),
                ),
              ),
              _GlassInputRow(
                child: Row(
                  children: [
                    const SizedBox(width: 14),
                    Icon(LucideIcons.mail, size: 20,
                        color: c.foreground.withValues(alpha: 0.8)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _emailCtrl.text,
                        style: TextStyle(
                          color: c.foreground.withValues(alpha: 0.7),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _GlassInputRow(
                child: Row(
                  children: [
                    const SizedBox(width: 14),
                    GestureDetector(
                      onTap: _isPasswordValid
                          ? () =>
                              setState(() => _showPassword = !_showPassword)
                          : null,
                      child: Icon(
                        _isPasswordValid
                            ? (_showPassword
                                ? LucideIcons.eyeOff
                                : LucideIcons.eye)
                            : LucideIcons.lock,
                        size: 20,
                        color: c.foreground.withValues(alpha: 0.8),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _passwordCtrl,
                        focusNode: _passwordFocus,
                        obscureText: !_showPassword,
                        onSubmitted: (_) => _goToConfirmOrSubmit(),
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(color: c.foreground),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          hintText: 'Password',
                          hintStyle: TextStyle(
                              color: c.foreground.withValues(alpha: 0.6)),
                        ),
                      ),
                    ),
                    if (_isPasswordValid)
                      _ArrowButton(
                          onPressed: _goToConfirmOrSubmit, colors: c),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _GoBackButton(onPressed: _goBack, colors: c),
            ],
          ),
        _AuthStep.confirmPassword => Column(
            key: const ValueKey('confirm-input'),
            children: [
              _GlassInputRow(
                child: Row(
                  children: [
                    const SizedBox(width: 14),
                    GestureDetector(
                      onTap: _isConfirmValid
                          ? () =>
                              setState(() => _showConfirm = !_showConfirm)
                          : null,
                      child: Icon(
                        _isConfirmValid
                            ? (_showConfirm
                                ? LucideIcons.eyeOff
                                : LucideIcons.eye)
                            : LucideIcons.lock,
                        size: 20,
                        color: c.foreground.withValues(alpha: 0.8),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _confirmCtrl,
                        focusNode: _confirmFocus,
                        obscureText: !_showConfirm,
                        onSubmitted: (_) => _handleConfirmSubmit(),
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(color: c.foreground),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          hintText: 'Confirm Password',
                          hintStyle: TextStyle(
                              color: c.foreground.withValues(alpha: 0.6)),
                        ),
                      ),
                    ),
                    if (_isConfirmValid)
                      _ArrowButton(
                          onPressed: _handleConfirmSubmit, colors: c),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _GoBackButton(onPressed: _goBack, colors: c),
            ],
          ),
      },
    );
  }

  Widget _buildModeToggle(SongnestColors c) {
    return GestureDetector(
      onTap: () {
        setState(() {
          _mode = _mode == _AuthMode.login ? _AuthMode.signup : _AuthMode.login;
          _step = _AuthStep.email;
          _passwordCtrl.clear();
          _confirmCtrl.clear();
          _showPassword = false;
          _showConfirm = false;
        });
      },
      child: Text(
        _mode == _AuthMode.login
            ? "New here? Create an account"
            : "Already have an account? Log in",
        style: TextStyle(
          fontSize: 14,
          color: c.foreground.withValues(alpha: 0.7),
        ),
      ),
    );
  }

  Widget _buildModal(SongnestColors c) {
    return GestureDetector(
      onTap: (_modalStatus == _ModalStatus.error ||
              _modalStatus == _ModalStatus.success)
          ? _closeModal
          : null,
      child: Container(
        color: Colors.black54,
        alignment: Alignment.center,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 24),
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: c.card.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: c.border, width: 3),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_modalStatus == _ModalStatus.error) ...[
                if (_modalStatus == _ModalStatus.error)
                  Align(
                    alignment: Alignment.topRight,
                    child: GestureDetector(
                      onTap: _closeModal,
                      child: Icon(LucideIcons.x, size: 20, color: c.mutedForeground),
                    ),
                  ),
                Icon(LucideIcons.circleAlert, size: 48, color: c.destructive),
                const SizedBox(height: 16),
                Text(
                  _modalError,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: c.foreground,
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _closeModal,
                  style: FilledButton.styleFrom(
                    backgroundColor: c.primary,
                    foregroundColor: c.primaryForeground,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24, vertical: 12),
                  ),
                  child: const Text('Try Again'),
                ),
              ] else if (_modalStatus == _ModalStatus.loading) ...[
                SizedBox(
                  width: 48,
                  height: 48,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    color: c.primary,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  _mode == _AuthMode.signup
                      ? 'Signing you up...'
                      : 'Signing you in...',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: c.foreground,
                  ),
                ),
              ] else if (_modalStatus == _ModalStatus.success) ...[
                Icon(LucideIcons.partyPopper,
                    size: 48, color: Colors.green.shade400),
                const SizedBox(height: 16),
                Text(
                  'Welcome Aboard!',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: c.foreground,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

enum _ModalStatus { closed, loading, error, success }

class _GlassInputRow extends StatelessWidget {
  const _GlassInputRow({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      height: 52,
      decoration: BoxDecoration(
        color: c.card.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: c.foreground.withValues(alpha: 0.12),
        ),
      ),
      child: child,
    );
  }
}

class _ArrowButton extends StatelessWidget {
  const _ArrowButton({required this.onPressed, required this.colors});

  final VoidCallback onPressed;
  final SongnestColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: IconButton(
        onPressed: onPressed,
        icon: Icon(LucideIcons.arrowRight, size: 20, color: colors.foreground),
        style: IconButton.styleFrom(
          backgroundColor: colors.card.withValues(alpha: 0.5),
          shape: const CircleBorder(),
        ),
      ),
    );
  }
}

class _GoBackButton extends StatelessWidget {
  const _GoBackButton({required this.onPressed, required this.colors});

  final VoidCallback onPressed;
  final SongnestColors colors;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.arrowLeft, size: 16,
              color: colors.foreground.withValues(alpha: 0.7)),
          const SizedBox(width: 6),
          Text(
            'Go back',
            style: TextStyle(
              fontSize: 14,
              color: colors.foreground.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}

class _OAuthButton extends StatelessWidget {
  const _OAuthButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    required this.colors,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final SongnestColors colors;

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null;
    return Opacity(
      opacity: disabled ? 0.4 : 1.0,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          side: BorderSide(color: colors.foreground.withValues(alpha: 0.15)),
          backgroundColor: colors.card.withValues(alpha: 0.3),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildProviderLogo(label, 20),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: colors.foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProviderLogo(String provider, double size) {
    if (provider == 'Google') {
      return SvgPicture.string(
        _kGoogleSvg,
        width: size,
        height: size,
      );
    } else if (provider == 'GitHub') {
      return SvgPicture.string(
        _kGithubSvg,
        width: size,
        height: size,
        colorFilter: ColorFilter.mode(colors.foreground, BlendMode.srcIn),
      );
    }
    return Icon(icon, size: size, color: colors.foreground);
  }
}

class _GradientBackground extends StatelessWidget {
  const _GradientBackground({required this.colors});

  final SongnestColors colors;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _GradientPainter(colors: colors),
      size: Size.infinite,
    );
  }
}

class _GradientPainter extends CustomPainter {
  _GradientPainter({required this.colors});

  final SongnestColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final paint1 = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.5, 0.8),
        radius: 0.7,
        colors: [
          colors.primary.withValues(alpha: 0.4),
          colors.primary.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 50);

    final paint2 = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.6, -0.4),
        radius: 0.6,
        colors: [
          colors.accent.withValues(alpha: 0.5),
          colors.accent.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 40);

    final paint3 = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.7, 0.6),
        radius: 0.5,
        colors: [
          colors.destructive.withValues(alpha: 0.3),
          colors.destructive.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 60);

    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), paint1);
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), paint2);
    canvas.drawCircle(
      Offset(w * 0.8, h * 0.5),
      math.min(w, h) * 0.4,
      paint3,
    );
  }

  @override
  bool shouldRepaint(covariant _GradientPainter old) => false;
}

// ── Inline SVG brand icons (from Simple Icons / Google branding) ────

const _kGoogleSvg = '''
<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">
  <path d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92a5.06 5.06 0 0 1-2.2 3.32v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.1z" fill="#4285F4"/>
  <path d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z" fill="#34A853"/>
  <path d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.07H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.93l2.85-2.22.81-.62z" fill="#FBBC05"/>
  <path d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.07l3.66 2.84c.87-2.6 3.3-4.53 6.16-4.53z" fill="#EA4335"/>
</svg>
''';

const _kGithubSvg = '''
<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">
  <path d="M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12"/>
</svg>
''';
