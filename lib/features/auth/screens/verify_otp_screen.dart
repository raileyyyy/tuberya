import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../routes/app_routes.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/auth_header_banner.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/labeled_text_field.dart';
import '../auth_service.dart';

class VerifyOTPScreen extends StatefulWidget {
  const VerifyOTPScreen({super.key});

  @override
  State<VerifyOTPScreen> createState() => _VerifyOTPScreenState();
}

class _VerifyOTPScreenState extends State<VerifyOTPScreen> {
  static const _cooldown = Duration(seconds: 60);

  final _formKey = GlobalKey<FormState>();
  final _codeController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _authService = AuthService.instance;

  bool _isVerifying = false;
  bool _isResetting = false;
  int _cooldownRemaining = 0;
  Timer? _cooldownTicker;

  String? _email;

  @override
  void initState() {
    super.initState();
    final args = ModalRoute.of(context)?.settings.arguments as Map?;
    _email = args?['email'] as String?;
    _startCooldown();
  }

  @override
  void dispose() {
    _cooldownTicker?.cancel();
    _codeController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _startCooldown() {
    setState(() => _cooldownRemaining = _cooldown.inSeconds);
    _cooldownTicker?.cancel();
    _cooldownTicker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() => _cooldownRemaining--);
      if (_cooldownRemaining <= 0) timer.cancel();
    });
  }

  Future<void> _resendCode() async {
    if (_email == null || _email!.isEmpty) return;

    setState(() => _isVerifying = true);

    try {
      await _authService.sendPasswordResetEmail(_email!);
      if (!mounted) return;
      _startCooldown();
      DialogHelper.showSnackbarSuccess(context, 'Reset link sent again.');
    } on AuthException catch (error) {
      if (!mounted) return;
      DialogHelper.showSnackbarError(context, _getErrorMessage(error));
    } finally {
      if (mounted) setState(() => _isVerifying = false);
    }
  }

  static String _getErrorMessage(AuthException error) {
    switch (error.code) {
      case 'user-not-found':
        return 'No account found for this email address.';
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'too-many-requests':
        return 'Too many attempts. Please try again later.';
      case 'network-request-failed':
        return 'Network error. Please check your connection.';
      default:
        return error.message;
    }
  }

  Future<void> _handleReset() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isResetting = true);

    try {
      await _authService.confirmPasswordReset(
        _codeController.text,
        _newPasswordController.text,
      );
      if (!mounted) return;
      DialogHelper.showSnackbarSuccess(context, 'Password reset successfully.');
      Navigator.pushNamedAndRemoveUntil(context, AppRoutes.login, (r) => false);
    } on AuthException catch (error) {
      if (!mounted) return;
      DialogHelper.showSnackbarError(context, _getErrorMessage(error));
    } finally {
      if (mounted) setState(() => _isResetting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    final cardTop = topInset + kAuthHeaderContentHeight - kAuthCardOverlap;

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
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        size: 56,
                        color: ThemeColors.getPrimary(context),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'Enter the Code',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.displaySmall?.copyWith(
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'We sent a reset link to $_email. Open it and enter '
                        'the code here, then set your new password.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: ThemeColors.getTextSecondary(context),
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 28),
                      LabeledTextField(
                        label: 'Reset Code',
                        controller: _codeController,
                        hintText: '123456',
                        icon: Icons.lock_outline,
                        keyboardType: TextInputType.number,
                        validator: (value) {
                          final trimmed = value?.trim() ?? '';
                          if (trimmed.isEmpty) return 'Reset code is required.';
                          if (!RegExp(r'^\d{6}$').hasMatch(trimmed)) {
                            return 'The code is six digits.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),
                      LabeledTextField(
                        label: 'New Password',
                        controller: _newPasswordController,
                        obscureText: true,
                        icon: Icons.lock_outline,
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'New password is required.';
                          }
                          if (value.length < 6) {
                            return 'Password must be at least 6 characters.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),
                      LabeledTextField(
                        label: 'Confirm New Password',
                        controller: _confirmPasswordController,
                        obscureText: true,
                        icon: Icons.lock_outline,
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'Please confirm your new password.';
                          }
                          if (value != _newPasswordController.text) {
                            return 'Passwords do not match.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 28),
                      CustomButton(
                        label: 'Reset Password',
                        isLoading: _isResetting,
                        onPressed: _isResetting ? null : _handleReset,
                      ),
                      const SizedBox(height: 12),
                      if (_cooldownRemaining > 0) ...[
                        CustomButton(
                          label: 'Resend Code (${_cooldownRemaining}s)',
                          isOutlined: true,
                          isLoading: _isVerifying,
                          onPressed: _isVerifying ? null : _resendCode,
                        ),
                      ] else ...[
                        CustomButton(
                          label: 'Resend Code',
                          isOutlined: true,
                          isLoading: _isVerifying,
                          onPressed: _isVerifying ? null : _resendCode,
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Go back'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}