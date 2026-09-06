import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../models/app_user.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/loading_indicator.dart';
import '../../auth/auth_service.dart';

class RegistrationApprovalsScreen extends StatefulWidget {
  const RegistrationApprovalsScreen({super.key});

  @override
  State<RegistrationApprovalsScreen> createState() =>
      _RegistrationApprovalsScreenState();
}

class _RegistrationApprovalsScreenState
    extends State<RegistrationApprovalsScreen> {
  final _authService = AuthService.instance;
  final _busy = <String>{};

  Future<void> _approve(AppUser applicant, {required bool grantAdmin}) async {
    if (grantAdmin) {
      final confirmed = await DialogHelper.showConfirmationDialog(
        context,
        title: 'Grant admin access?',
        message: '${applicant.name} will be able to approve other '
            'registrations and read every resident profile.',
        confirmText: 'Grant Admin',
        isDangerous: true,
      );
      if (!confirmed) return;
    }

    setState(() => _busy.add(applicant.id));
    try {
      await _authService.approveRegistration(applicant, grantAdmin: grantAdmin);
      if (!mounted) return;
      DialogHelper.showSnackbarSuccess(
        context,
        grantAdmin
            ? '${applicant.name} approved as an admin.'
            : '${applicant.name} approved.',
      );
    } on AuthException catch (error) {
      if (!mounted) return;
      DialogHelper.showSnackbarError(context, error.message);
    } finally {
      if (mounted) setState(() => _busy.remove(applicant.id));
    }
  }

  Future<void> _reject(AppUser applicant) async {
    final confirmed = await DialogHelper.showConfirmationDialog(
      context,
      title: 'Decline registration?',
      message: '${applicant.name} will not be able to sign in.',
      confirmText: 'Decline',
      isDangerous: true,
    );
    if (!confirmed) return;

    setState(() => _busy.add(applicant.id));
    try {
      await _authService.rejectRegistration(applicant);
      if (!mounted) return;
      DialogHelper.showSnackbarSuccess(context, '${applicant.name} declined.');
    } on AuthException catch (error) {
      if (!mounted) return;
      DialogHelper.showSnackbarError(context, error.message);
    } finally {
      if (mounted) setState(() => _busy.remove(applicant.id));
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
              title: 'Registrations',
              subtitle: 'Approve new accounts',
            ),
            Positioned(
              top: cardTop,
              left: 0,
              right: 0,
              bottom: 0,
              child: AppContentCard(
                child: StreamBuilder<List<AppUser>>(
                  stream: _authService.watchPendingRegistrations(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return const EmptyState(
                        icon: Icons.lock_outline,
                        message:
                            'Could not load registrations. Only an approved '
                            'admin can review them.',
                      );
                    }
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const LoadingIndicator();
                    }

                    final applicants = snapshot.data ?? const <AppUser>[];
                    if (applicants.isEmpty) {
                      return const EmptyState(
                        icon: Icons.inbox_outlined,
                        message: 'Nothing to review. New registrations will '
                            'appear here.',
                      );
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppSectionHeader(
                          title: 'Pending Registrations',
                          subtitle:
                              '${applicants.length} awaiting review',
                        ),
                        const SizedBox(height: 16),
                        for (final applicant in applicants)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _ApplicantCard(
                              applicant: applicant,
                              isBusy: _busy.contains(applicant.id),
                              onApproveResident: () =>
                                  _approve(applicant, grantAdmin: false),
                              onApproveAdmin: () =>
                                  _approve(applicant, grantAdmin: true),
                              onReject: () => _reject(applicant),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ApplicantCard extends StatelessWidget {
  final AppUser applicant;
  final bool isBusy;
  final VoidCallback onApproveResident;
  final VoidCallback onApproveAdmin;
  final VoidCallback onReject;

  const _ApplicantCard({
    required this.applicant,
    required this.isBusy,
    required this.onApproveResident,
    required this.onApproveAdmin,
    required this.onReject,
  });

  @override
  Widget build(BuildContext context) {
    final askedForAdmin = applicant.requestedRole == AppConstants.roleAdmin;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ThemeColors.getBorderColor(context)),
        color: ThemeColors.getCardBackground(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  applicant.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
              if (askedForAdmin)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    color: ThemeColors.getSuspectBackground(context),
                  ),
                  child: Text(
                    'Requested Admin',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: ThemeColors.getSuspect(context),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            applicant.displayIdentifier,
            style: TextStyle(
              fontSize: 13,
              color: ThemeColors.getTextSecondary(context),
            ),
          ),
          if (applicant.phone != null && applicant.email != null) ...[
            const SizedBox(height: 2),
            Text(
              applicant.phone!,
              style: TextStyle(
                fontSize: 13,
                color: ThemeColors.getTextSecondary(context),
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (isBusy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: LoadingIndicator(),
            )
          else
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: onReject,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ThemeColors.getLeakDetected(context),
                      side: BorderSide(
                        color: ThemeColors.getLeakDetected(context),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('Decline'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: onApproveResident,
                    child: const Text('Resident'),
                  ),
                ),
                if (askedForAdmin) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: onApproveAdmin,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: ThemeColors.getPrimaryDark(context),
                      ),
                      child: const Text('Admin'),
                    ),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}
