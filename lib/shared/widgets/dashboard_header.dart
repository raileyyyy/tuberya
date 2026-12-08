import 'package:flutter/material.dart';
import '../../core/theme/app_styles.dart';
import 'app_header_banner.dart';

class DashboardHeader extends StatelessWidget {
  const DashboardHeader({
    super.key,
    this.isAdmin = false,
    this.name,
    required this.actions,
  });
  final bool isAdmin;

  /// Signed-in user's display name; the first word is used in the greeting.
  final String? name;
  final List<Widget> actions;

  String get _greeting {
    final first = name?.trim().split(RegExp(r'\s+')).first ?? '';
    return first.isEmpty ? 'Dashboard' : 'Hi, $first';
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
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
                      width: 28,
                      height: 28,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'TuBerya',
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              for (final action in actions)
                Padding(padding: const EdgeInsets.only(left: 4), child: action),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            _greeting,
            style: AppText.pageTitle.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 2),
          Text(
            isAdmin ? 'Administrator' : 'Resident',
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              color: Colors.white.withValues(alpha: 0.75),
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
