import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../routes/app_routes.dart';
import '../../../shared/layouts/admin_shell.dart';
import '../../../shared/widgets/account_monitoring_settings.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/info_tile.dart';
import '../../auth/auth_service.dart';

class AdminSettingsScreen extends StatefulWidget {
  const AdminSettingsScreen({super.key});

  @override
  State<AdminSettingsScreen> createState() => _AdminSettingsScreenState();
}

class _AdminSettingsScreenState extends State<AdminSettingsScreen> {
  Future<void> _handleLogout() async {
    final confirmed = await DialogHelper.showConfirmationDialog(
      context,
      title: 'Sign out?',
      message: 'You will need to sign in again to see your alerts.',
      confirmText: 'Sign out',
      cancelText: 'Cancel',
      isDangerous: true,
    );

    if (!confirmed || !mounted) return;

    try {
      await AuthService.instance.signOut();
    } on AuthException catch (error) {
      if (mounted) DialogHelper.showSnackbarError(context, error.message);
      return;
    }

    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(
      context,
      AppRoutes.startup,
      (route) => false,
    );
  }

  Future<void> _editName() async {
    final changed = await showEditDisplayNameDialog(context);
    if (changed && mounted) {
      setState(() {});
      DialogHelper.showSnackbarSuccess(context, 'Display name updated.');
    }
  }

  Future<void> _verifyPhone() async {
    final linked = await Navigator.pushNamed(context, AppRoutes.linkPhone);
    if (linked == true && mounted) {
      await AuthService.instance.refreshProfile();
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final themeProvider = context.watch<ThemeProvider>();

    return SizedBox.expand(
      child: AppPageLayout(
        header: AppHeaderBanner(
          leading: AppHeaderBackButton(
            onPressed: () => AdminShell.switchTab(context, 0),
          ),
          titleContent: AppHeaderAvatarTitle(
            name: user?.name ?? 'Admin',
            subtitle: user?.isAdmin == true
                ? 'Admin account'
                : 'Resident account',
          ),
        ),
        child: AppContentCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AppSectionHeader(title: 'Account information'),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: ThemeColors.getCardBackground(context),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: ThemeColors.getBorderColor(context),
                  ),
                ),
                child: Column(
                  children: [
                    InfoTile(
                      icon: Icons.person_outline_rounded,
                      label: 'Display name',
                      value: user?.name.isNotEmpty == true ? user!.name : '—',
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _editName,
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('Edit name'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    InfoTile(
                      icon: Icons.email_outlined,
                      label: 'Email',
                      value: user?.email ?? '—',
                    ),
                    const SizedBox(height: 16),
                    InfoTile(
                      icon: Icons.smartphone_outlined,
                      label: 'Phone number',
                      value: user?.phone ?? 'Not verified',
                    ),
                    if (user?.phone == null) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _verifyPhone,
                          icon: const Icon(Icons.verified_outlined, size: 18),
                          label: const Text('Verify phone number'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: ThemeColors.getPrimary(context),
                            side: BorderSide(
                              color: ThemeColors.getPrimary(context),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    InfoTile(
                      icon: Icons.badge_outlined,
                      label: 'Role',
                      value: user?.isAdmin == true ? 'Admin' : 'Resident',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 26),
              const AppSectionHeader(title: 'User management'),
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.how_to_reg_outlined),
                  title: const Text('Registration approvals'),
                  subtitle: const Text(
                    'Review and approve new resident and admin accounts.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () =>
                      Navigator.pushNamed(context, AppRoutes.adminApprovals),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.manage_accounts_outlined),
                  title: const Text('Manage accounts'),
                  subtitle: const Text(
                    'View, edit, or disable resident accounts.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pushNamed(
                    context,
                    AppRoutes.adminUserManagement,
                  ),
                ),
              ),
              const SizedBox(height: 26),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.privacy_tip_outlined),
                  title: const Text('Privacy settings'),
                  subtitle: const Text(
                    'Control notification previews and review account access.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pushNamed(context, AppRoutes.privacy),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.notifications_outlined),
                  title: const Text('Notifications'),
                  subtitle: const Text(
                    'View your inbox and manage push delivery.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () =>
                      Navigator.pushNamed(context, AppRoutes.notifications),
                ),
              ),
              const SizedBox(height: 26),
              const AppSectionHeader(title: 'Monitoring'),
              const SizedBox(height: 12),
              const SimulationModeCard(),
              const SizedBox(height: 26),
              const AppSectionHeader(title: 'Appearance'),
              const SizedBox(height: 12),
              Card(
                child: SwitchListTile(
                  title: const Text('Dark mode'),
                  subtitle: const Text('Switch between light and dark theme.'),
                  value: themeProvider.isDarkMode,
                  onChanged: (value) => themeProvider.setDarkMode(value),
                ),
              ),
              const SizedBox(height: 26),
              CustomButton(
                label: 'Sign out',
                icon: Icons.logout,
                isOutlined: true,
                onPressed: _handleLogout,
              ),
              const SizedBox(height: 16),
              Center(
                child: Text(
                  '${AppConstants.appName} v${AppConstants.appVersion}',
                  style: TextStyle(
                    color: ThemeColors.getTextTertiary(context),
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
