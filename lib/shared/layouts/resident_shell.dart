import 'package:flutter/material.dart';

import '../../core/theme/theme_colors.dart';
import '../../features/resident/screens/alert_history_screen.dart';
import '../../features/resident/screens/alerts_screen.dart';
import '../../features/resident/screens/home_screen.dart';
import '../../features/resident/screens/reports_screen.dart';

/// Persistent shell for the resident bottom-nav tabs (Dashboard, Alerts,
/// History, Reports).
///
/// Tab switches update an [IndexedStack] index instead of pushing a new
/// route, so they're instant with no page transition, and each tab's own
/// state/stream subscriptions stay alive underneath instead of being torn
/// down and rebuilt every switch. Secondary screens (Sensor Connections,
/// Account Settings, Alert Detail) are unaffected by this — they're still
/// pushed on top of this shell as normal routes with their usual
/// transition, since "drilling into a screen" should still feel different
/// from "switching tabs."
class ResidentShell extends StatefulWidget {
  final int initialIndex;

  const ResidentShell({super.key, this.initialIndex = 0});

  @override
  State<ResidentShell> createState() => ResidentShellState();

  /// Switches the active tab from anywhere below this widget in the tree —
  /// e.g. a "View All" link or a back arrow that logically points at
  /// another tab — without going through the [Navigator].
  static void switchTab(BuildContext context, int index) {
    context.findAncestorStateOfType<ResidentShellState>()?.switchTab(index);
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
          HomeScreen(),
          AlertsScreen(),
          AlertHistoryScreen(),
          ReportsScreen(),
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
