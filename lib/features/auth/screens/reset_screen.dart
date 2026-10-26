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

class ResetScreen extends StatefulWidget {
  const ResetScreen({super.key});

  @override
  State<ResetScreen> createState() => _ResetScreenState();
}

class _ResetScreenState extends State<ResetScreen> {
  static const _cooldown = Duration(seconds: 60);

  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _authService = AuthService.instance;

  bool _isLoading = false;
  int _cooldownRemaining = 0;
  Timer? _cooldownTicker;

  @override
  void dispose() {
    _cooldownTicker?.cancel();
    _emailController.dispose();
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

  Future<void> _sendResetLink() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      await _authService.sendPasswordResetEmail(_emailController.text);
      if (!mounted) return;

      _startCooldown();
      if (!mounted) return;
      DialogHelper.showSnackbarSuccess(
        context,
        'Password reset link sent. Please check your email.',
      );
      // Optionally navigate back to login after a short delay
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) {
          Navigator.popUntil(
            context,
            (route) => route.settings.name == AppRoutes.login,
          );
        }
      });
    } on AuthException catch (error) {
      if (!mounted) return;
      DialogHelper.showSnackbarError(context, _getErrorMessage(error));
    } finally {
      if (mounted) setState(() => _isLoading = false);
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
                        Icons.lock_reset_outlined,
                        size: 56,
                        color: ThemeColors.getPrimary(context),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'Forgot Password',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.displaySmall?.copyWith(
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Enter your email and we will send you a password '
                        'reset link. Please check your inbox to reset your password.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: ThemeColors.getTextSecondary(context),
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 28),
                      LabeledTextField(
                        label: 'Email',
                        controller: _emailController,
                        hintText: 'your.email@example.com',
                        icon: Icons.email_outlined,
                        keyboardType: TextInputType.emailAddress,
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Email is required.';
                          }
                          if (!value.contains('@')) {
                            return 'Enter a valid email.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 28),
                      CustomButton(
                        label: _cooldownRemaining > 0
                            ? 'Sent (${_cooldownRemaining}s)'
                            : 'Send Reset Link',
                        isLoading: _isLoading,
                        onPressed: _isLoading ? null : _sendResetLink,
                      ),
                      const SizedBox(height: 16),
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Back to Sign In'),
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