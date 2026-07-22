import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/theme/theme_provider.dart';
import '../../core/utils/dialog_helper.dart';
import '../../features/auth/auth_service.dart';
import '../../routes/app_routes.dart';

/// Scaffold shared by admin-facing screens: overview, node management,
/// threshold/schedule configuration, and diagnostics.
class AdminScaffold extends StatelessWidget {
  final String? title;
  final Widget body;
  final int currentIndex;
  final List<Widget>? actions;

  const AdminScaffold({
    super.key,
    this.title,
    required this.body,
    required this.currentIndex,
    this.actions,
  });

  Future<void> _handleLogout(BuildContext context) async {
    final confirmed = await DialogHelper.showConfirmationDialog(
      context,
      title: 'Confirm Logout',
      message: 'Are you sure you want to logout?',
      confirmText: 'Logout',
      cancelText: 'Cancel',
      isDangerous: true,
    );

    if (!confirmed) return;

    await AuthService.instance.signOut();

    if (!context.mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, AppRoutes.startup, (route) => false);
  }

  void _onNavigationChanged(BuildContext context, int index) {
    if (index == currentIndex) return;

    switch (index) {
      case 0:
        Navigator.pushReplacementNamed(context, AppRoutes.adminDashboard);
        break;
      case 1:
        Navigator.pushReplacementNamed(context, AppRoutes.nodeManagement);
        break;
      case 2:
        Navigator.pushReplacementNamed(context, AppRoutes.systemConfig);
        break;
      case 3:
        Navigator.pushReplacementNamed(context, AppRoutes.systemDiagnostics);
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, _) {
        final appBarActions = <Widget>[
          ...?actions,
          IconButton(
            onPressed: () => themeProvider.toggleTheme(),
            tooltip: themeProvider.isDarkMode ? 'Light Mode' : 'Dark Mode',
            icon: Icon(themeProvider.isDarkMode ? Icons.light_mode : Icons.dark_mode),
          ),
          IconButton(
            onPressed: () => _handleLogout(context),
            tooltip: 'Logout',
            icon: const Icon(Icons.logout),
          ),
        ];

        return Scaffold(
          appBar: title != null ? AppBar(title: Text(title!), actions: appBarActions) : null,
          body: body,
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: ThemeColors.getBorderColor(context))),
            ),
            child: BottomNavigationBar(
              currentIndex: currentIndex,
              onTap: (index) => _onNavigationChanged(context, index),
              type: BottomNavigationBarType.fixed,
              selectedFontSize: 12,
              unselectedFontSize: 12,
              items: const [
                BottomNavigationBarItem(icon: Icon(Icons.dashboard_outlined), activeIcon: Icon(Icons.dashboard), label: 'Overview'),
                BottomNavigationBarItem(icon: Icon(Icons.sensors_outlined), activeIcon: Icon(Icons.sensors), label: 'Nodes'),
                BottomNavigationBarItem(icon: Icon(Icons.tune), activeIcon: Icon(Icons.tune), label: 'Config'),
                BottomNavigationBarItem(icon: Icon(Icons.monitor_heart_outlined), activeIcon: Icon(Icons.monitor_heart), label: 'System'),
              ],
            ),
          ),
        );
      },
    );
  }
}
