import 'package:flutter/material.dart';

import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../models/app_user.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/auth_header_banner.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/labeled_text_field.dart';
import '../auth_service.dart';

class PhoneLoginScreen extends StatefulWidget {
  const PhoneLoginScreen({super.key});

  @override
  State<PhoneLoginScreen> createState() => _PhoneLoginScreenState();
}

enum _Step { enterNumber, enterCode }

class _PhoneLoginScreenState extends State<PhoneLoginScreen> {
  final _numberFormKey = GlobalKey<FormState>();
  final _codeFormKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _codeController = TextEditingController();
  final _authService = AuthService.instance;

  _Step _step = _Step.enterNumber;
  bool _isLoading = false;
  String? _verificationId;
  int? _resendToken;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  void _goToLanding(AppUser user) {
    Navigator.pushNamedAndRemoveUntil(
      context,
      _authService.landingRouteFor(user),
      (route) => false,
    );
  }

  Future<void> _sendCode({bool resend = false}) async {
    if (!resend && !_numberFormKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      await _authService.startPhoneVerification(
        phoneNumber: _phoneController.text,
        name: _nameController.text,
        resendToken: resend ? _resendToken : null,
        onCodeSent: (verificationId, resendToken) {
          if (!mounted) return;
          setState(() {
            _verificationId = verificationId;
            _resendToken = resendToken;
            _step = _Step.enterCode;
            _isLoading = false;
          });
          DialogHelper.showSnackbarSuccess(
            context,
            'Verification code sent to ${_phoneController.text.trim()}.',
          );
        },
        onAutoVerified: (user) {
          if (!mounted) return;
          setState(() => _isLoading = false);
          _goToLanding(user);
        },
        onFailed: (error) {
          if (!mounted) return;
          setState(() => _isLoading = false);
          DialogHelper.showSnackbarError(
            context,
            AuthService.getPhoneErrorMessage(error),
          );
        },
      );
    } on AuthException catch (error) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      DialogHelper.showSnackbarError(
        context,
        AuthService.getPhoneErrorMessage(error),
      );
    }
  }

  Future<void> _confirmCode() async {
    if (!_codeFormKey.currentState!.validate()) return;
    final verificationId = _verificationId;
    if (verificationId == null) return;

    setState(() => _isLoading = true);

    try {
      final user = await _authService.confirmSmsCode(
        verificationId: verificationId,
        smsCode: _codeController.text,
        name: _nameController.text,
      );

      if (!mounted) return;
      _goToLanding(user);
    } on AuthException catch (error) {
      if (!mounted) return;
      DialogHelper.showSnackbarError(
        context,
        AuthService.getPhoneErrorMessage(error),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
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
                child: _step == _Step.enterNumber
                    ? _buildNumberStep(context)
                    : _buildCodeStep(context),
              ),
            ),
            Positioned(
              top: topInset + 4,
              left: 4,
              child: BackButton(
                color: Colors.white,
                onPressed: () => Navigator.maybePop(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNumberStep(BuildContext context) {
    return Form(
      key: _numberFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Sign in with Phone',
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 6),
          Text(
            'We will text you a six-digit verification code.',
            style: TextStyle(color: ThemeColors.getTextSecondary(context)),
          ),
          const SizedBox(height: 28),
          LabeledTextField(
            label: 'Name',
            controller: _nameController,
            hintText: 'Full Name',
            icon: Icons.person_outline,
            validator: (value) => (value == null || value.trim().isEmpty)
                ? 'Name is required.'
                : null,
          ),
          const SizedBox(height: 16),
          LabeledTextField(
            label: 'Phone Number',
            controller: _phoneController,
            hintText: '+639171234567',
            icon: Icons.smartphone_outlined,
            keyboardType: TextInputType.phone,
            validator: (value) {
              final trimmed = value?.trim() ?? '';
              if (trimmed.isEmpty) return 'Phone number is required.';
              // Firebase requires E.164, so the country code is not optional.
              if (!RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(trimmed)) {
                return 'Use the international format, e.g. +639171234567.';
              }
              return null;
            },
          ),
          const SizedBox(height: 28),
          CustomButton(
            label: 'Send Code',
            isLoading: _isLoading,
            onPressed: _isLoading ? null : _sendCode,
          ),
        ],
      ),
    );
  }

  Widget _buildCodeStep(BuildContext context) {
    return Form(
      key: _codeFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Enter Code',
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 6),
          Text(
            'Sent to ${_phoneController.text.trim()}',
            style: TextStyle(color: ThemeColors.getTextSecondary(context)),
          ),
          const SizedBox(height: 28),
          LabeledTextField(
            label: 'Verification Code',
            controller: _codeController,
            hintText: '123456',
            icon: Icons.lock_outline,
            keyboardType: TextInputType.number,
            validator: (value) {
              final trimmed = value?.trim() ?? '';
              if (trimmed.isEmpty) return 'Verification code is required.';
              if (!RegExp(r'^\d{6}$').hasMatch(trimmed)) {
                return 'The code is six digits.';
              }
              return null;
            },
          ),
          const SizedBox(height: 28),
          CustomButton(
            label: 'Verify & Continue',
            isLoading: _isLoading,
            onPressed: _isLoading ? null : _confirmCode,
          ),
          const SizedBox(height: 12),
          CustomButton(
            label: 'Resend Code',
            isOutlined: true,
            onPressed: _isLoading ? null : () => _sendCode(resend: true),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: _isLoading
                ? null
                : () => setState(() {
                      _step = _Step.enterNumber;
                      _codeController.clear();
                    }),
            child: const Text('Use a different number'),
          ),
        ],
      ),
    );
  }
}
