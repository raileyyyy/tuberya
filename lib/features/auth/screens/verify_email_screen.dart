import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../routes/app_routes.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/auth_header_banner.dart';
import '../../../shared/widgets/custom_button.dart';
import '../auth_service.dart';

class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({super.key});

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  static const _pollInterval = Duration(seconds: 4);
  static const _resendCooldown = Duration(seconds: 45);

  final _authService = AuthService.instance;

  Timer? _poll;
  Timer? _cooldownTicker;
  bool _isChecking = false;
  bool _isResending = false;
  int _cooldownRemaining = 0;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(_pollInterval, (_) => _check(silent: true));
    _startCooldown();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _cooldownTicker?.cancel();
    super.dispose();
  }

  void _startCooldown() {
    setState(() => _cooldownRemaining = _resendCooldown.inSeconds);
    _cooldownTicker?.cancel();
    _cooldownTicker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() => _cooldownRemaining--);
      if (_cooldownRemaining <= 0) timer.cancel();
    });
  }

  Future<void> _check({bool silent = false}) async {
    if (_isChecking) return;
    if (!silent) setState(() => _isChecking = true);

    try {
      final verified = await _authService.refreshEmailVerification();
      if (!mounted) return;

      if (!verified) {
        if (!silent) {
          DialogHelper.showSnackbarError(
            context,
            'Not verified yet. Open the link in your inbox, then try again.',
          );
        }
        return;
      }

      _poll?.cancel();
      final user = await _authService.refreshProfile();
      if (!mounted) return;

      Navigator.pushNamedAndRemoveUntil(
        context,
        user == null ? AppRoutes.login : _authService.landingRouteFor(user),
        (route) => false,
      );
    } catch (_) {
      if (!mounted || silent) return;
      DialogHelper.showSnackbarError(
        context,
        'Could not check your verification status. Please try again.',
      );
    } finally {
      if (mounted && !silent) setState(() => _isChecking = false);
    }
  }

  Future<void> _resend() async {
    setState(() => _isResending = true);
    try {
      await _authService.sendEmailVerification();
      if (!mounted) return;
      DialogHelper.showSnackbarSuccess(context, 'Verification email sent.');
      _startCooldown();
    } on AuthException catch (error) {
      if (!mounted) return;
      DialogHelper.showSnackbarError(context, error.message);
    } finally {
      if (mounted) setState(() => _isResending = false);
    }
  }

  Future<void> _signOut() async {
    await _authService.signOut();
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, AppRoutes.login, (r) => false);
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    final cardTop = topInset + kAuthHeaderContentHeight - kAuthCardOverlap;
    final email = _authService.currentUser?.email ?? 'your email address';

    return Scaffold(
      body: SizedBox.expand(
        child: Stack(
          children: [
            const AuthHeaderBanner(),
            Positioned(
              top: cardTop,
              left: 0,
              right: 0,
              bottom: 0,
              child: AppContentCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      Icons.mark_email_unread_outlined,
                      size: 56,
                      color: ThemeColors.getPrimary(context),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Verify Your Email',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.displaySmall?.copyWith(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'We sent a verification link to $email. Open it, then '
                      'come back — this screen updates on its own.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: ThemeColors.getTextSecondary(context),
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 28),
                    CustomButton(
                      label: "I've Verified",
                      isLoading: _isChecking,
                      onPressed: _isChecking ? null : _check,
                    ),
                    const SizedBox(height: 12),
                    CustomButton(
                      label: _cooldownRemaining > 0
                          ? 'Resend Email (${_cooldownRemaining}s)'
                          : 'Resend Email',
                      isOutlined: true,
                      isLoading: _isResending,
                      onPressed: (_cooldownRemaining > 0 || _isResending)
                          ? null
                          : _resend,
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _signOut,
                      child: const Text('Use a different account'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
