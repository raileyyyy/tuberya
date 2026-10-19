import '../../../shared/widgets/app_header_banner.dart';
import 'package:flutter/material.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../models/app_user.dart';
import '../../../routes/app_routes.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/auth_header_banner.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/labeled_text_field.dart';
import '../auth_service.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _phoneController = TextEditingController();
  final _codeController = TextEditingController();
  final _codeFormKey = GlobalKey<FormState>();
  final _authService = AuthService.instance;

  String _selectedRole = AppConstants.roleResident;
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;

  bool _awaitingSmsCode = false;
  String? _verificationId;
  int? _resendToken;
  AppUser? _newUser;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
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

  Future<void> _handleRegister() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final user = await _authService.registerWithEmailAndPassword(
        name: _nameController.text,
        email: _emailController.text,
        password: _passwordController.text,
        requestedRole: _selectedRole,
      );

      if (!mounted) return;
      _newUser = user;
      await _sendLinkCode();
    } on AuthException catch (error) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      DialogHelper.showSnackbarError(
        context,
        AuthService.getRegisterErrorMessage(error),
      );
    }
  }

  Future<void> _sendLinkCode({bool resend = false}) async {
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
            _awaitingSmsCode = true;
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
          setState(() {
            _isLoading = false;
            _awaitingSmsCode = true;
          });
          DialogHelper.showSnackbarError(
            context,
            AuthService.getPhoneErrorMessage(error),
          );
        },
      );
    } on AuthException catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _awaitingSmsCode = true;
      });
      DialogHelper.showSnackbarError(
        context,
        AuthService.getPhoneErrorMessage(error),
      );
    }
  }

  Future<void> _confirmLinkCode() async {
    if (!_codeFormKey.currentState!.validate()) return;
    final verificationId = _verificationId;
    if (verificationId == null) return;

    setState(() => _isLoading = true);

    try {
      final user = await _authService.confirmPhoneLinkSmsCode(
        verificationId: verificationId,
        smsCode: _codeController.text,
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

  void _skipPhoneLinking() {
    final user = _newUser;
    if (user == null) return;
    _goToLanding(user);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SizedBox.expand(
        child: AppPageLayout(
          header: const AuthHeaderBanner(),
          child: AppContentCard(
            child: _awaitingSmsCode
                ? _buildCodeStep(context)
                : Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Create Account',
                          style: Theme.of(context).textTheme.displaySmall
                              ?.copyWith(
                                fontSize: 26,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Sign up to get started',
                          style: TextStyle(
                            color: ThemeColors.getTextSecondary(context),
                          ),
                        ),
                        const SizedBox(height: 28),
                        LabeledTextField(
                          label: 'Name',
                          controller: _nameController,
                          hintText: 'Full Name',
                          icon: Icons.person_outline,
                          validator: (value) =>
                              (value == null || value.trim().isEmpty)
                              ? 'Name is required.'
                              : null,
                        ),
                        const SizedBox(height: 16),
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
                        const SizedBox(height: 16),
                        LabeledTextField(
                          label: 'Password',
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          icon: Icons.lock_outline,
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                          ),
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return 'Password is required.';
                            }
                            if (value.length < 6) {
                              return 'Password must be at least 6 characters.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),
                        LabeledTextField(
                          label: 'Confirm Password',
                          controller: _confirmPasswordController,
                          obscureText: _obscureConfirmPassword,
                          icon: Icons.lock_outline,
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscureConfirmPassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () => setState(
                              () => _obscureConfirmPassword =
                                  !_obscureConfirmPassword,
                            ),
                          ),
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return 'Please confirm your password.';
                            }
                            if (value != _passwordController.text) {
                              return 'Passwords do not match.';
                            }
                            return null;
                          },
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
                            if (trimmed.isEmpty) {
                              return 'Phone number is required.';
                            }
                            // Firebase requires E.164, so the country code is not optional.
                            if (!RegExp(
                              r'^\+[1-9]\d{7,14}$',
                            ).hasMatch(trimmed)) {
                              return 'Use the international format, e.g. +639171234567.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Role',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _RoleOption(
                                label: 'Resident',
                                icon: Icons.home_outlined,
                                isSelected:
                                    _selectedRole == AppConstants.roleResident,
                                onTap: () => setState(
                                  () =>
                                      _selectedRole = AppConstants.roleResident,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _RoleOption(
                                label: 'Admin',
                                icon: Icons.engineering_outlined,
                                isSelected:
                                    _selectedRole == AppConstants.roleAdmin,
                                onTap: () => setState(
                                  () => _selectedRole = AppConstants.roleAdmin,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _selectedRole == AppConstants.roleAdmin
                              ? 'Admin accounts are granted by an existing administrator. '
                                    'Your request will be reviewed after you verify your email.'
                              : 'An administrator reviews every new account before it can sign in.',
                          style: TextStyle(
                            fontSize: 12,
                            color: ThemeColors.getTextSecondary(context),
                          ),
                        ),
                        const SizedBox(height: 28),
                        CustomButton(
                          label: 'Create Account',
                          isLoading: _isLoading,
                          onPressed: _handleRegister,
                        ),
                        const SizedBox(height: 20),
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Already have an account? ',
                              style: TextStyle(
                                color: ThemeColors.getTextSecondary(context),
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: () => Navigator.pushReplacementNamed(
                                context,
                                AppRoutes.login,
                              ),
                              child: const Text(
                                'Sign in',
                                style: TextStyle(
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
          ),
        ),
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
            'Verify Your Phone',
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
              fontSize: 26,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Your account is created. Enter the code sent to '
            '${_phoneController.text.trim()} to link this number, so you can '
            'also sign in by phone.',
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
            onPressed: _isLoading ? null : _confirmLinkCode,
          ),
          const SizedBox(height: 12),
          CustomButton(
            label: 'Resend Code',
            isOutlined: true,
            onPressed: _isLoading ? null : () => _sendLinkCode(resend: true),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: _isLoading ? null : _skipPhoneLinking,
            child: const Text('Skip for now'),
          ),
        ],
      ),
    );
  }
}

class _RoleOption extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _RoleOption({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final primary = ThemeColors.getPrimary(context);
    final borderColor = isSelected
        ? primary
        : ThemeColors.getBorderColor(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor, width: isSelected ? 2 : 1),
          color: isSelected
              ? primary.withValues(alpha: 0.08)
              : ThemeColors.getCardBackground(context),
        ),
        child: Column(
          children: [
            Icon(
              icon,
              color: isSelected
                  ? primary
                  : ThemeColors.getTextSecondary(context),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                color: isSelected
                    ? primary
                    : ThemeColors.getTextSecondary(context),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
