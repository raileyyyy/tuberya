import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../models/leak_alert.dart';
import '../../../routes/app_routes.dart';
import '../../../services/alert_repository.dart';
import '../../../services/alert_service.dart';
import '../../../shared/widgets/account_monitoring_settings.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/info_tile.dart';
import '../../auth/auth_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  // Created once so rebuilds do not reopen the Firestore listener.
  late final _alerts = AlertRepository.instance.watch(
    householdId: AlertService.instance.currentHouseholdId,
  );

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

    return Scaffold(
      body: SizedBox.expand(
        child: AppPageLayout(
          header: AppHeaderBanner(
            leading: AppHeaderBackButton(
              onPressed: () => Navigator.pop(context),
            ),
            titleContent: AppHeaderAvatarTitle(
              name: user?.name ?? 'Resident',
              subtitle: user?.isAdmin == true
                  ? 'Admin account'
                  : 'Resident account',
            ),
          ),
          child: AppContentCard(
            child: StreamBuilder<AlertFeed>(
              stream: _alerts,
              builder: (context, snapshot) {
                final alerts = snapshot.data?.alerts ?? const <LeakAlert>[];
                final countsKnown =
                    snapshot.hasData && !snapshot.data!.serverUnavailable;
                final leakCount = alerts.where((a) => a.isLeakDetected).length;

                return Column(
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
                            value: user?.name.isNotEmpty == true
                                ? user!.name
                                : '—',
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
                                icon: const Icon(
                                  Icons.verified_outlined,
                                  size: 18,
                                ),
                                label: const Text('Verify phone number'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: ThemeColors.getPrimary(
                                    context,
                                  ),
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
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.privacy_tip_outlined),
                        title: const Text('Privacy settings'),
                        subtitle: const Text(
                          'Control notification previews and review account access.',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () =>
                            Navigator.pushNamed(context, AppRoutes.privacy),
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
                        onTap: () => Navigator.pushNamed(
                          context,
                          AppRoutes.notifications,
                        ),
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
                        subtitle: const Text(
                          'Switch between light and dark theme.',
                        ),
                        value: themeProvider.isDarkMode,
                        onChanged: (value) => themeProvider.setDarkMode(value),
                      ),
                    ),
                    const SizedBox(height: 26),
                    const AppSectionHeader(title: 'Usage statistics'),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _StatTile(
                            value: countsKnown ? '${alerts.length}' : '—',
                            label: 'Total alerts',
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _StatTile(
                            value: countsKnown ? '$leakCount' : '—',
                            label: 'Leaks detected',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _StatTile(
                            value: user?.daysActive?.toString() ?? '—',
                            label: 'Days active',
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: _StatTile(value: '—', label: 'Uptime'),
                        ),
                      ],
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
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String value;
  final String label;

  const _StatTile({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: ThemeColors.getCardBackground(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ThemeColors.getBorderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(
              color: ThemeColors.getTextPrimary(context),
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: ThemeColors.getTextSecondary(context),
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}
