import 'package:flutter/material.dart';

import '../../core/theme/theme_colors.dart';
import '../../features/admin/screens/dashboard_screen.dart';
import '../../features/admin/screens/node_management_screen.dart';
import '../../features/admin/screens/system_config_screen.dart';
import '../../features/admin/screens/system_diagnostics_screen.dart';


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
          NodeManagementScreen(),
          SystemConfigScreen(),
          SystemDiagnosticsScreen(),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: ThemeColors.getBorderColor(context))),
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
              label: 'Overview',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.sensors_outlined),
              activeIcon: Icon(Icons.sensors),
              label: 'Nodes',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.tune),
              activeIcon: Icon(Icons.tune),
              label: 'Config',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.monitor_heart_outlined),
              activeIcon: Icon(Icons.monitor_heart),
              label: 'System',
            ),
          ],
        ),
      ),
    );
  }
}