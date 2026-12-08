import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_styles.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/theme/theme_provider.dart';
import '../../features/auth/auth_service.dart';
import '../../routes/app_routes.dart';
import '../layouts/admin_shell.dart';

/// The header and rounded sheet share one scroll surface, so large text
/// grows naturally rather than being clipped by a fixed header height.
class AppPageLayout extends StatelessWidget {
  const AppPageLayout({super.key, required this.header, required this.child});
  final Widget header;
  final Widget child;
  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light.copyWith(
      statusBarColor: Colors.transparent,
    ),
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            ThemeColors.getHeaderGradientStart(context),
            ThemeColors.getHeaderGradientEnd(context),
          ],
        ),
      ),
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(child: header),
          SliverLayoutBuilder(
            builder: (context, constraints) {
              final remaining =
                  constraints.viewportMainAxisExtent -
                  constraints.precedingScrollExtent;
              return SliverToBoxAdapter(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: remaining > 0 ? remaining : 0,
                  ),
                  child: child,
                ),
              );
            },
          ),
        ],
      ),
    ),
  );
}

class AppHeaderBanner extends StatelessWidget {
  const AppHeaderBanner({
    super.key,
    this.leading,
    this.actions = const [],
    this.title,
    this.subtitle,
    this.titleContent,
    this.showThemeToggle = true,
    this.showSettings = true,
  }) : assert(titleContent != null || title != null);
  final Widget? leading;
  final List<Widget> actions;
  final String? title;
  final String? subtitle;
  final Widget? titleContent;

  /// Every page header carries the theme toggle and a settings shortcut so
  /// both are one tap away wherever the user is.
  final bool showThemeToggle;

  /// Turned off on the settings screens themselves.
  final bool showSettings;
  @override
  Widget build(BuildContext context) {
    final toolbarActions = [
      ...actions,
      if (showThemeToggle) const HeaderThemeButton(),
      if (showSettings) const HeaderSettingsButton(),
    ];
    final hasToolbar = leading != null || toolbarActions.isNotEmpty;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, hasToolbar ? 4 : 24, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hasToolbar) ...[
              Row(children: [?leading, const Spacer(), ...toolbarActions]),
              const SizedBox(height: 12),
            ],
            titleContent ??
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title!,
                      style: AppText.pageTitle.copyWith(color: Colors.white),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.75),
                          fontSize: 14,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ],
                ),
          ],
        ),
      ),
    );
  }
}

class AppHeaderBackButton extends StatelessWidget {
  const AppHeaderBackButton({super.key, required this.onPressed});
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => AppHeaderIconButton(
    icon: Icons.arrow_back_rounded,
    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
    onPressed: onPressed,
  );
}

class AppHeaderIconButton extends StatelessWidget {
  const AppHeaderIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    tooltip: tooltip,
    icon: Icon(icon, color: Colors.white, size: 22),
    style: IconButton.styleFrom(
      minimumSize: const Size(48, 48),
      shape: RoundedRectangleBorder(borderRadius: AppRadius.mediumAll),
    ),
  );
}

/// Light/dark toggle backed by [ThemeProvider]. Widget tests often mount a
/// screen without the provider, so a missing provider falls back to the
/// current brightness instead of throwing.
class HeaderThemeButton extends StatelessWidget {
  const HeaderThemeButton({super.key});
  @override
  Widget build(BuildContext context) {
    ThemeProvider? provider;
    try {
      provider = Provider.of<ThemeProvider>(context);
    } on ProviderNotFoundException {
      provider = null;
    }
    final dark =
        provider?.isDarkMode ?? Theme.of(context).brightness == Brightness.dark;
    return AppHeaderIconButton(
      icon: dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
      tooltip: dark ? 'Switch to light theme' : 'Switch to dark theme',
      onPressed: () => provider?.toggleTheme(),
    );
  }
}

/// Opens the signed-in user's settings: the Settings tab for administrators
/// and the settings page for residents. Hidden while nobody is signed in.
class HeaderSettingsButton extends StatelessWidget {
  const HeaderSettingsButton({super.key});

  static void open(BuildContext context) {
    final user = AuthService.instance.currentUser;
    if (user == null) return;
    if (!user.isAdmin) {
      Navigator.pushNamed(context, AppRoutes.settings);
      return;
    }
    final shell = context.findAncestorStateOfType<AdminShellState>();
    if (shell != null) {
      shell.switchTab(AdminShell.settingsTab);
    } else {
      Navigator.pushNamedAndRemoveUntil(
        context,
        AppRoutes.adminSettings,
        (_) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (AuthService.instance.currentUser == null) {
      return const SizedBox.shrink();
    }
    return AppHeaderIconButton(
      icon: Icons.settings_outlined,
      tooltip: 'Settings',
      onPressed: () => open(context),
    );
  }
}

class AppHeaderAvatarTitle extends StatelessWidget {
  const AppHeaderAvatarTitle({
    super.key,
    required this.name,
    required this.subtitle,
  });
  final String name;
  final String subtitle;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          shape: BoxShape.circle,
        ),
        child: const Icon(
          Icons.person_outline_rounded,
          color: Colors.white,
          size: 28,
        ),
      ),
      const SizedBox(width: 16),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: AppText.pageTitle.copyWith(color: Colors.white)),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(color: Colors.white70, fontSize: 14),
            ),
          ],
        ),
      ),
    ],
  );
}
