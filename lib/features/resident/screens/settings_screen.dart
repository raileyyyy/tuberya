import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../models/leak_alert.dart';
import '../../../routes/app_routes.dart';
import '../../../services/mock_data_service.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/auth_content_card.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/resident_header_banner.dart';
import '../../auth/auth_service.dart';

/// Combines the manuscript's Account, Privacy Settings, and Notifications
/// modules into a single settings screen.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

/// Header content height below the status bar inset — taller than
/// [kResidentHeaderContentHeight] because the avatar + name/role row (44)
/// is taller than a plain title/subtitle pair. top padding (14) + back
/// button row (32) + spacing (10) + avatar row (44) + bottom padding (40).
const _kSettingsHeaderHeight = 140.0;

class _SettingsScreenState extends State<SettingsScreen> {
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

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final topInset = MediaQuery.of(context).padding.top;
    final cardTop = topInset + _kSettingsHeaderHeight - kResidentCardOverlap;

    return Scaffold(
      body: SizedBox.expand(
        child: Stack(
          children: [
            ResidentHeaderBanner(
              leading: ResidentHeaderBackButton(onPressed: () => Navigator.pop(context)),
              titleContent: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.18),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.person_outline, color: Colors.white, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user?.name ?? 'Resident',
                          style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          user?.isAdmin == true ? 'Admin Account' : 'Resident Account',
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              top: cardTop,
              left: 0,
              right: 0,
              bottom: 0,
              child: AuthContentCard(
                child: StreamBuilder<List<LeakAlert>>(
                  stream: MockDataService.instance.watchAlerts(),
                  builder: (context, snapshot) {
                    final alerts = snapshot.data ?? const <LeakAlert>[];
                    final leakCount = alerts.where((a) => a.isLeakDetected).length;

                    return Column(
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
                              _InfoTile(icon: Icons.email_outlined, label: 'Email', value: user?.email ?? '—'),
                              const SizedBox(height: 16),
                              _InfoTile(
                                icon: Icons.badge_outlined,
                                label: 'Role',
                                value: user?.isAdmin == true ? 'Admin' : 'Resident',
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 26),
                        const AppSectionHeader(title: 'Usage Statistics'),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(child: _StatTile(value: '${alerts.length}', label: 'Total Alerts')),
                            const SizedBox(width: 12),
                            Expanded(child: _StatTile(value: '$leakCount', label: 'Leaks Detected')),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            // No account-age or sensor-uptime metric exists in the
                            // data model yet — these two are illustrative
                            // placeholders (same convention as the rest of
                            // MockDataService's seeded demo values) pending a
                            // real backing field.
                            const Expanded(child: _StatTile(value: '45', label: 'Days Active')),
                            const SizedBox(width: 12),
                            const Expanded(child: _StatTile(value: '99.2%', label: 'Uptime')),
                          ],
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

class _InfoTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoTile({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final primary = ThemeColors.getPrimary(context);

    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: primary.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
          child: Icon(icon, color: primary, size: 18),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: ThemeColors.getTextTertiary(context), fontSize: 12)),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(color: ThemeColors.getTextPrimary(context), fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ],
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
            style: TextStyle(color: ThemeColors.getTextPrimary(context), fontSize: 22, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(color: ThemeColors.getTextSecondary(context), fontSize: 12)),
        ],
      ),
    );
  }
}
