import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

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

  // GitHub device flow state.
  String _githubUserCode = '';
  String _githubVerificationUri = '';
  bool _githubPollCancelled = false;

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

  Future<void> _doGoogleSignIn() async {
    if (_modalStatus != _ModalStatus.closed) return;
    setState(() => _modalStatus = _ModalStatus.loading);
    try {
      final api = ref.read(accountsApiProvider);
      final authorizeUrl =
          await api.googleStartUrl(returnTo: 'songnest://auth');
      final resultUrl = await FlutterWebAuth2.authenticate(
        url: authorizeUrl,
        callbackUrlScheme: 'songnest',
      );
      final fragment = Uri.parse(resultUrl).fragment;
      const prefix = 'songnest_auth=';
      if (!fragment.startsWith(prefix)) {
        throw const AccountsApiException('Invalid Google response');
      }
      final pairJson = Uri.decodeComponent(fragment.substring(prefix.length));
      final pair =
          TokenPair.fromJson(jsonDecode(pairJson) as Map<String, dynamic>);
      await ref.read(authProvider.notifier).completeOAuthLogin(pair);
      if (!mounted) return;
      setState(() => _modalStatus = _ModalStatus.success);
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (mounted) widget.onSuccess?.call();
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      if (e.code == 'CANCELED') {
        setState(() {
          _modalStatus = _ModalStatus.closed;
          _modalError = '';
        });
        return;
      }
      setState(() {
        _modalStatus = _ModalStatus.error;
        _modalError = 'Google sign-in failed — try again.';
      });
    } catch (e) {
      if (!mounted) return;
      final msg = e is AccountsApiException
          ? e.message
          : 'Google sign-in failed — try again.';
      setState(() {
        _modalStatus = _ModalStatus.error;
        _modalError = msg;
      });
    }
  }

  Future<void> _doGitHubSignIn() async {
    if (_modalStatus != _ModalStatus.closed) return;
    setState(() => _modalStatus = _ModalStatus.loading);
    _githubPollCancelled = false;
    try {
      final api = ref.read(accountsApiProvider);
      final device = await api.githubDeviceStart();
      if (!mounted) return;
      setState(() {
        _githubUserCode = device.userCode;
        _githubVerificationUri = device.verificationUri;
        _modalStatus = _ModalStatus.githubDevice;
      });
      launchUrl(Uri.parse(device.verificationUri),
          mode: LaunchMode.externalApplication);
      final pair = await _pollGitHubDevice(
          api, device.deviceCode, device.interval);
      await ref.read(authProvider.notifier).completeOAuthLogin(pair);
      if (!mounted) return;
      setState(() => _modalStatus = _ModalStatus.success);
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (mounted) widget.onSuccess?.call();
      });
    } catch (e) {
      if (!mounted) return;
      if (_githubPollCancelled) {
        setState(() {
          _modalStatus = _ModalStatus.closed;
          _modalError = '';
        });
        return;
      }
      final msg = e is AccountsApiException
          ? e.message
          : 'GitHub sign-in failed — try again.';
      setState(() {
        _modalStatus = _ModalStatus.error;
        _modalError = msg;
      });
    }
  }

  Future<TokenPair> _pollGitHubDevice(
      AccountsApi api, String deviceCode, int interval) async {
    while (mounted && !_githubPollCancelled) {
      await Future.delayed(Duration(seconds: interval));
      if (!mounted || _githubPollCancelled) break;
      try {
        return await api.githubDevicePoll(deviceCode);
      } on GitHubDevicePendingException {
        continue;
      }
    }
    throw const AccountsApiException('Cancelled');
  }

  void _cancelGitHubDevice() {
    _githubPollCancelled = true;
    setState(() {
      _modalStatus = _ModalStatus.closed;
      _modalError = '';
    });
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
                    onPressed: _doGoogleSignIn,
                    colors: c,
                  ),
                  const SizedBox(width: 12),
                  _OAuthButton(
                    label: 'GitHub',
                    icon: Icons.code_rounded,
                    onPressed: _doGitHubSignIn,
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
      onTap: _modalStatus == _ModalStatus.error
          ? _closeModal
          : _modalStatus == _ModalStatus.success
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
              ] else if (_modalStatus == _ModalStatus.githubDevice) ...[
                Icon(Icons.code_rounded, size: 48, color: c.foreground),
                const SizedBox(height: 16),
                Text(
                  'Enter this code on GitHub',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: c.foreground,
                  ),
                ),
                const SizedBox(height: 12),
                GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: _githubUserCode));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: const Text('Code copied!'),
                        duration: const Duration(seconds: 2),
                        backgroundColor: c.card,
                      ),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24, vertical: 12),
                    decoration: BoxDecoration(
                      color: c.muted,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: c.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _githubUserCode,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            fontFamily: 'JetBrainsMono',
                            letterSpacing: 4,
                            color: c.foreground,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Icon(LucideIcons.copy,
                            size: 18, color: c.mutedForeground),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: c.mutedForeground,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Waiting for approval...',
                      style: TextStyle(
                        fontSize: 13,
                        color: c.mutedForeground,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    OutlinedButton(
                      onPressed: () {
                        launchUrl(Uri.parse(_githubVerificationUri),
                            mode: LaunchMode.externalApplication);
                      },
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: c.border),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                      ),
                      child: Text(
                        'Open GitHub',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: c.foreground,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    TextButton(
                      onPressed: _cancelGitHubDevice,
                      child: Text(
                        'Cancel',
                        style: TextStyle(color: c.mutedForeground),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

enum _ModalStatus { closed, loading, error, success, githubDevice }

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
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: const Color(0xFFEA4335),
          borderRadius: BorderRadius.circular(2),
        ),
        child: Center(
          child: Text(
            'G',
            style: TextStyle(
              color: Colors.white,
              fontSize: size * 0.6,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      );
    } else if (provider == 'GitHub') {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: colors.foreground,
          borderRadius: BorderRadius.circular(2),
        ),
        child: Center(
          child: Icon(Icons.code_rounded,
              size: size * 0.65, color: colors.background),
        ),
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
