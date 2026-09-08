import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../routes/app_routes.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/auth_header_banner.dart';
import '../../../shared/widgets/custom_button.dart';
import '../auth_service.dart';

class PendingApprovalScreen extends StatefulWidget {
  const PendingApprovalScreen({super.key});

  @override
  State<PendingApprovalScreen> createState() => _PendingApprovalScreenState();
}

class _PendingApprovalScreenState extends State<PendingApprovalScreen> {
  static const _pollInterval = Duration(seconds: 10);

  final _authService = AuthService.instance;

  Timer? _poll;
  bool _isChecking = false;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(_pollInterval, (_) => _check(silent: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _check({bool silent = false}) async {
    if (_isChecking) return;
    if (!silent) setState(() => _isChecking = true);

    try {
      final user = await _authService.refreshProfile();
      if (!mounted) return;

      if (user != null && user.isApproved) {
        _poll?.cancel();
        Navigator.pushNamedAndRemoveUntil(
          context,
          _authService.routeForRole(user.role),
          (route) => false,
        );
        return;
      }

      if (!silent) {
        setState(() {});
        String message;
        if (user != null && user.isDisabled) {
          message = 'This account has been disabled by an administrator.';
        } else if (user != null && user.isRejected) {
          message = 'This registration was declined.';
        } else {
          message =
              'Still awaiting review. We will let you in as soon as it is approved.';
        }
        DialogHelper.showSnackbarError(context, message);
      }
    } catch (_) {
      if (!mounted || silent) return;
      DialogHelper.showSnackbarError(
        context,
        'Could not check your status. Please try again.',
      );
    } finally {
      if (mounted && !silent) setState(() => _isChecking = false);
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
    final user = _authService.currentUser;
    final rejected = user?.isRejected ?? false;
    final disabled = user?.isDisabled ?? false;
    final notAllowed = rejected || disabled;
    final askedForAdmin = user?.requestedRole == AppConstants.roleAdmin;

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
                      notAllowed
                          ? Icons.cancel_outlined
                          : Icons.hourglass_top_outlined,
                      size: 56,
                      color: notAllowed
                          ? ThemeColors.getLeakDetected(context)
                          : ThemeColors.getSuspect(context),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      disabled
                          ? 'Account Disabled'
                          : rejected
                              ? 'Registration Declined'
                              : 'Awaiting Approval',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.displaySmall?.copyWith(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      disabled
                          ? 'This account has been disabled by an '
                              'administrator. Contact your system administrator '
                              'if you think this is a mistake.'
                          : rejected
                              ? 'An administrator declined this registration. '
                                  'Contact your system administrator if you think '
                                  'this is a mistake.'
                              : askedForAdmin
                                  ? 'Your email is verified. An administrator still '
                                      'needs to review your request for an Admin '
                                      'account before you can sign in.'
                                  : 'Your email is verified. An administrator still '
                                      'needs to approve your account before you can '
                                      'sign in.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: ThemeColors.getTextSecondary(context),
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 28),
                    if (!notAllowed) ...[
                      CustomButton(
                        label: 'Check Again',
                        isLoading: _isChecking,
                        onPressed: _isChecking ? null : _check,
                      ),
                      const SizedBox(height: 12),
                    ],
                    CustomButton(
                      label: 'Sign Out',
                      isOutlined: true,
                      onPressed: _signOut,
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
