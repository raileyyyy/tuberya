import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../models/user_settings.dart';
import '../../../routes/app_routes.dart';
import '../../../services/settings_service.dart';
import '../../../shared/layouts/admin_shell.dart';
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
  late final Stream<UserSettings> _settings =
      SettingsService.instance.watchSettings();

  Future<void> _handleLogout() async {
    final confirmed = await DialogHelper.showConfirmationDialog(
      context,
      title: 'Confirm Logout',
      message: 'Are you sure you want to logout?',
      confirmText: 'Logout',
      cancelText: 'Cancel',
      isDangerous: true,
    );

    if (!confirmed || !mounted) return;

    await AuthService.instance.signOut();

    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(
      context,
      AppRoutes.startup,
      (route) => false,
    );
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
    final topInset = MediaQuery.of(context).padding.top;
    final cardTop = topInset + kAppAvatarHeaderContentHeight - kAppCardOverlap;

    return SizedBox.expand(
      child: Stack(
        children: [
          AppHeaderBanner(
            leading: AppHeaderBackButton(onPressed: () => AdminShell.switchTab(context, 0)),
            titleContent: AppHeaderAvatarTitle(
              name: user?.name ?? 'Admin',
              subtitle: user?.isAdmin == true ? 'Admin Account' : 'Resident Account',
            ),
          ),
          Positioned(
            top: cardTop,
            left: 0,
            right: 0,
            bottom: 0,
            child: AppContentCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AppSectionHeader(title: 'Account Information'),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: ThemeColors.getCardBackground(context),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: ThemeColors.getBorderColor(context)),
                    ),
                    child: Column(
                      children: [
                        InfoTile(icon: Icons.email_outlined, label: 'Email', value: user?.email ?? '—'),
                        const SizedBox(height: 16),
                        InfoTile(
                          icon: Icons.smartphone_outlined,
                          label: 'Phone Number',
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
                                side: BorderSide(color: ThemeColors.getPrimary(context)),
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
                  const AppSectionHeader(title: 'User Management'),
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.how_to_reg_outlined),
                      title: const Text('Registration Approvals'),
                      subtitle: const Text(
                        'Review and approve new resident and admin accounts.',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pushNamed(
                        context,
                        AppRoutes.adminApprovals,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.manage_accounts_outlined),
                      title: const Text('Manage Accounts'),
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
                  const AppSectionHeader(title: 'Appearance'),
                  const SizedBox(height: 12),
                  Card(
                    child: SwitchListTile(
                      title: const Text('Dark Mode'),
                      subtitle: const Text('Switch between light and dark theme.'),
                      value: themeProvider.isDarkMode,
                      onChanged: (value) => themeProvider.setDarkMode(value),
                    ),
                  ),
                  const SizedBox(height: 26),
                  const AppSectionHeader(title: 'Notifications'),
                  const SizedBox(height: 12),
                  StreamBuilder<UserSettings>(
                    stream: _settings,
                    initialData: SettingsService.instance.settings,
                    builder: (context, snapshot) {
                      final settings =
                          snapshot.data ?? SettingsService.instance.settings;

                      return Card(
                        child: SwitchListTile(
                          title: const Text('Push Notifications'),
                          subtitle: const Text(
                            'Get notified when a suspect condition or leak is detected.',
                          ),
                          value: settings.pushNotifications,
                          onChanged: (value) => SettingsService.instance
                              .setPushNotifications(value),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 26),
                  CustomButton(
                    label: 'Sign Out',
                    icon: Icons.logout,
                    isOutlined: true,
                    onPressed: _handleLogout,
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: Text(
                      '${AppConstants.appName} v${AppConstants.appVersion}',
                      style: TextStyle(color: ThemeColors.getTextTertiary(context), fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
