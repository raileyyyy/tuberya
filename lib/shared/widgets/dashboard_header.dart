import 'package:flutter/material.dart';
import 'app_header_banner.dart';

class DashboardHeader extends StatelessWidget {
  const DashboardHeader({
    super.key,
    this.isAdmin = false,
    required this.actions,
  });
  final bool isAdmin;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Image.asset(
                      'assets/branding/tuberya-mark.png',
                      width: 34,
                      height: 34,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'TuBerya',
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                          fontSize: 18,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              for (final action in actions)
                Padding(padding: const EdgeInsets.only(left: 8), child: action),
            ],
          ),
          const SizedBox(height: 22),
          Text(
            isAdmin ? 'System overview.' : 'Your pipeline.',
            style: const TextStyle(
              fontFamily: 'Poppins',
              fontWeight: FontWeight.w600,
              fontSize: 28,
              height: 1.2,
              letterSpacing: -0.8,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            isAdmin
                ? 'Monitor conditions. Prioritize action.'
                : 'Live readings from the sensors on your pipe.',
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: Colors.white.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Keeps dashboard control styling consistent with the rest of the app.
class DashboardThemeButton extends StatelessWidget {
  const DashboardThemeButton({
    super.key,
    required this.dark,
    required this.onPressed,
  });
  final bool dark;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => AppHeaderIconButton(
    icon: dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
    tooltip: dark ? 'Switch to light theme' : 'Switch to dark theme',
    onPressed: onPressed,
  );
}
