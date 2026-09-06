import 'package:flutter/material.dart';

import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/labeled_text_field.dart';
import '../auth_service.dart';

class LinkPhoneScreen extends StatefulWidget {
  const LinkPhoneScreen({super.key});

  @override
  State<LinkPhoneScreen> createState() => _LinkPhoneScreenState();
}

class _LinkPhoneScreenState extends State<LinkPhoneScreen> {
  final _numberFormKey = GlobalKey<FormState>();
  final _codeFormKey = GlobalKey<FormState>();
  final _phoneController = TextEditingController();
  final _codeController = TextEditingController();
  final _authService = AuthService.instance;

  bool _awaitingCode = false;
  bool _isLoading = false;
  String? _verificationId;
  int? _resendToken;

  @override
  void dispose() {
    _phoneController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  void _finish() {
    DialogHelper.showSnackbarSuccess(context, 'Phone number verified.');
    Navigator.pop(context, true);
  }

  Future<void> _sendCode({bool resend = false}) async {
    if (!resend && !_numberFormKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      await _authService.startPhoneLinkVerification(
        phoneNumber: _phoneController.text,
        resendToken: resend ? _resendToken : null,
        onCodeSent: (verificationId, resendToken) {
          if (!mounted) return;
          setState(() {
            _verificationId = verificationId;
            _resendToken = resendToken;
            _awaitingCode = true;
            _isLoading = false;
          });
          DialogHelper.showSnackbarSuccess(
            context,
            'Verification code sent to ${_phoneController.text.trim()}.',
          );
        },
        onAutoVerified: (_) {
          if (!mounted) return;
          setState(() => _isLoading = false);
          _finish();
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

  Future<void> _confirm() async {
    if (!_codeFormKey.currentState!.validate()) return;
    final verificationId = _verificationId;
    if (verificationId == null) return;

    setState(() => _isLoading = true);

    try {
      await _authService.confirmPhoneLinkSmsCode(
        verificationId: verificationId,
        smsCode: _codeController.text,
      );
      if (!mounted) return;
      _finish();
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
    final cardTop = topInset + kAppHeaderContentHeight - kAppCardOverlap;

    return Scaffold(
      body: SizedBox.expand(
        child: Stack(
          children: [
            AppHeaderBanner(
              leading: AppHeaderBackButton(
                onPressed: () => Navigator.pop(context),
              ),
              title: 'Phone Number',
              subtitle: 'Verify your number',
            ),
            Positioned(
              top: cardTop,
              left: 0,
              right: 0,
              bottom: 0,
              child: AppContentCard(
                child:
                    _awaitingCode ? _buildCodeStep(context) : _buildNumberStep(context),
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
            'Add your phone number',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'We will text you a six-digit code. Once verified you can also '
            'sign in with this number.',
            style: TextStyle(
              color: ThemeColors.getTextSecondary(context),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 24),
          LabeledTextField(
            label: 'Phone Number',
            controller: _phoneController,
            hintText: '+639171234567',
            icon: Icons.smartphone_outlined,
            keyboardType: TextInputType.phone,
            validator: (value) {
              final trimmed = value?.trim() ?? '';
              if (trimmed.isEmpty) return 'Phone number is required.';
              if (!RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(trimmed)) {
                return 'Use the international format, e.g. +639171234567.';
              }
              return null;
            },
          ),
          const SizedBox(height: 24),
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
            'Enter the code',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Sent to ${_phoneController.text.trim()}',
            style: TextStyle(color: ThemeColors.getTextSecondary(context)),
          ),
          const SizedBox(height: 24),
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
          const SizedBox(height: 24),
          CustomButton(
            label: 'Verify & Link',
            isLoading: _isLoading,
            onPressed: _isLoading ? null : _confirm,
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
                      _awaitingCode = false;
                      _codeController.clear();
                    }),
            child: const Text('Use a different number'),
          ),
        ],
      ),
    );
  }
}
