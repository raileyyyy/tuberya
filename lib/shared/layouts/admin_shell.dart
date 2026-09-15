import 'package:flutter/material.dart';

import '../../core/theme/theme_colors.dart';
import '../../features/admin/screens/admin_settings_screen.dart';
import '../../features/admin/screens/analysis_screen.dart';
import '../../features/admin/screens/dashboard_screen.dart';
import '../../features/admin/screens/reports_screen.dart';
import '../../features/admin/screens/system_config_screen.dart';

class AdminShell extends StatefulWidget {
  final int initialIndex;

  const AdminShell({super.key, this.initialIndex = 0});

  @override
  State<AdminShell> createState() => AdminShellState();

  static void switchTab(BuildContext context, int index) {
    context.findAncestorStateOfType<AdminShellState>()?.switchTab(index);
  }
}

class AdminShellState extends State<AdminShell> {
  late int _currentIndex = widget.initialIndex;

  void switchTab(int index) {
    if (index == _currentIndex) return;
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: const [
          DashboardScreen(),
          AnalysisScreen(),
          AdminReportsScreen(),
          SystemConfigScreen(),
          AdminSettingsScreen(),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: ThemeColors.getBorderColor(context)),
          ),
        ),
        child: BottomNavigationBar(
          currentIndex: _currentIndex,
          onTap: switchTab,
          type: BottomNavigationBarType.fixed,
          selectedFontSize: 12,
          unselectedFontSize: 12,
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.dashboard_outlined),
              activeIcon: Icon(Icons.dashboard),
              label: 'Dashboard',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.insights_outlined),
              activeIcon: Icon(Icons.insights),
              label: 'Analysis',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.description_outlined),
              activeIcon: Icon(Icons.description),
              label: 'Reports',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.tune),
              activeIcon: Icon(Icons.tune),
              label: 'Config',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.settings_outlined),
              activeIcon: Icon(Icons.settings),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }
}