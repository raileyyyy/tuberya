import 'package:flutter/material.dart';

import '../../core/theme/theme_colors.dart';
import '../../features/resident/screens/alert_history_screen.dart';
import '../../features/resident/screens/alerts_screen.dart';
import '../../features/resident/screens/home_screen.dart';
import '../../features/resident/screens/reports_screen.dart';

class ResidentShell extends StatefulWidget {
  final int initialIndex;

  const ResidentShell({super.key, this.initialIndex = 0});

  @override
  State<ResidentShell> createState() => ResidentShellState();

  static void switchTab(BuildContext context, int index) {
    context.findAncestorStateOfType<ResidentShellState>()?.switchTab(index);
  }

  static ResidentShellState? maybeOf(BuildContext context) {
    return context.findAncestorStateOfType<ResidentShellState>();
  }
}

class ResidentShellState extends State<ResidentShell> {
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
          HomeScreen(),          // 0 - Dashboard
          AlertsScreen(),        // 1 - Alerts
          AlertHistoryScreen(),  // 2 - History
          ReportsScreen(),       // 3 - Reports
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: ThemeColors.getBorderColor(context),
            ),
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
              icon: Icon(Icons.notifications_outlined),
              activeIcon: Icon(Icons.notifications),
              label: 'Alerts',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.history),
              activeIcon: Icon(Icons.history),
              label: 'History',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.description_outlined),
              activeIcon: Icon(Icons.description),
              label: 'Reports',
            ),
          ],
        ),
      ),
    );
  }
}