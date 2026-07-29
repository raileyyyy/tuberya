import 'package:flutter/material.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../routes/app_routes.dart';
import '../../../shared/widgets/auth_content_card.dart';
import '../../../shared/widgets/auth_header_banner.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/labeled_text_field.dart';
import '../auth_service.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _authService = AuthService.instance;

  bool _isLoading = false;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final user = await _authService.signInWithEmailAndPassword(
        email: _emailController.text,
        password: _passwordController.text,
      );

      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(
        context,
        _authService.routeForRole(user.role),
        (route) => false,
      );
    } on AuthException catch (error) {
      if (!mounted) return;
      DialogHelper.showSnackbarError(context, AuthService.getLoginErrorMessage(error));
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
              child: AuthContentCard(
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Welcome Back',
                        style: Theme.of(context).textTheme.displaySmall?.copyWith(
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Sign in to continue',
                        style: TextStyle(color: ThemeColors.getTextSecondary(context)),
                      ),
                      const SizedBox(height: 28),
                      LabeledTextField(
                        label: 'Email',
                        controller: _emailController,
                        hintText: 'your.email@example.com',
                        icon: Icons.email_outlined,
                        keyboardType: TextInputType.emailAddress,
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) return 'Email is required.';
                          if (!value.contains('@')) return 'Enter a valid email.';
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
                          icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                          onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) return 'Password is required.';
                          if (value.length < 6) return 'Password must be at least 6 characters.';
                          return null;
                        },
                      ),
                      const SizedBox(height: 28),
                      CustomButton(label: 'Sign In', isLoading: _isLoading, onPressed: _handleLogin),
                      const SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text("Don't have an account? ", style: TextStyle(color: ThemeColors.getTextSecondary(context))),
                          TextButton(
                            style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () => Navigator.pushNamed(context, AppRoutes.register),
                            child: const Text('Sign up', style: TextStyle(decoration: TextDecoration.underline)),
                          ),
                        ],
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
